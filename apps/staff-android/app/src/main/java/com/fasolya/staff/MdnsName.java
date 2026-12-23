// apps/staff-android/.../MdnsName.java — asks the shop's Wi-Fi itself where the shop PC is: the PC announces <slug>-fasolya.local with
// its current address (shop-pc/server/src/network/emergency.ts, multicast DNS, the way printers are found), and it answers with no
// internet and after the router gave it a new address. A name another device already had is announced as -2, -3 … -9, so all are
// asked. The answer is only a hint: ShopFinder makes the machine there prove itself.
// Everything that arrives is checked as it is read: anyone on the Wi-Fi can send anything here.
// Plain Java, no Android in it, so it is tested on any computer (MdnsNameTest).
package com.fasolya.staff;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.MulticastSocket;
import java.net.NetworkInterface;
import java.net.SocketTimeoutException;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Collection;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

final class MdnsName {
    private MdnsName() { }

    static final int PORT = 5353, WAIT_MS = 3_000, MORE_MS = 300, AGAIN_MS = 700;
    private static final byte[] GROUP = {(byte) 224, 0, 0, (byte) 251};
    private static final int A = 1, IN = 1;

    /** Puts the socket on the shop's network before it is used (ShopNetwork); may do nothing. */
    interface OnNetwork { void bind(DatagramSocket s) throws IOException; }

    /** The names a shop's PC may be announced as, the usual one first. */
    static List<String> names(String slug) {
        List<String> all = new ArrayList<>();
        all.add(slug + "-fasolya.local");
        for (int n = 2; n <= 9; n++) all.add(slug + "-fasolya-" + n + ".local");
        return all;
    }

    /** Asks for the shop's names on this network card, at most 3 seconds; after a first answer 0.3 seconds more, for the others. Why:
     *  whoever answers first may not be the PC (someone pretending, an old PC still on), and the real one's answer comes right
     *  after. Asked again every 0.7 seconds: Wi-Fi drops such messages easily. */
    static Collection<InetAddress> look(String slug, NetworkInterface card, OnNetwork network, int port) throws IOException {
        List<String> names = names(slug);
        Set<InetAddress> found = new LinkedHashSet<>();
        byte[] question = question(names), b = new byte[9_000];
        InetSocketAddress group = new InetSocketAddress(InetAddress.getByAddress(GROUP), port);
        // the answer is sent to everyone at this port, so we listen on it, beside Android's own name service
        try (MulticastSocket s = new MulticastSocket(port)) {
            network.bind(s);
            if (card != null) s.setNetworkInterface(card);
            s.joinGroup(group, card);
            s.setTimeToLive(255);
            long end = System.nanoTime() + WAIT_MS * 1_000_000L, askAt = System.nanoTime();
            while (System.nanoTime() < end && !Thread.currentThread().isInterrupted()) {
                if (System.nanoTime() >= askAt) {
                    s.send(new DatagramPacket(question, question.length, group));
                    askAt = System.nanoTime() + AGAIN_MS * 1_000_000L;
                }
                s.setSoTimeout((int) Math.max(1, (Math.min(askAt, end) - System.nanoTime()) / 1_000_000L));
                DatagramPacket p = new DatagramPacket(b, b.length);
                try { s.receive(p); } catch (SocketTimeoutException e) { continue; }
                boolean first = found.isEmpty();
                found.addAll(answers(b, p.getLength(), names));
                if (first && !found.isEmpty()) end = Math.min(end, System.nanoTime() + MORE_MS * 1_000_000L);
            }
        }
        return found;
    }

    /** One message asking for the address (A) of every name. */
    static byte[] question(List<String> names) {
        ByteArrayOutputStream out = new ByteArrayOutputStream();
        two(out, 0); two(out, 0); two(out, names.size()); two(out, 0); two(out, 0); two(out, 0);
        for (String name : names) {
            for (String part : name.split("\\.")) {
                byte[] p = part.getBytes(StandardCharsets.US_ASCII);
                out.write(p.length);
                out.write(p, 0, p.length);
            }
            out.write(0);
            two(out, A);
            two(out, IN);
        }
        return out.toByteArray();
    }

    /** The IPv4 addresses a message gives for these names; empty when it is a question, about something else, or broken. */
    static Collection<InetAddress> answers(byte[] b, int length, List<String> names) {
        Set<InetAddress> found = new LinkedHashSet<>();
        try {
            Reader r = new Reader(b, length);
            r.two();
            boolean answer = (r.two() & 0x8000) != 0;
            int questions = r.two(), records = r.two() + r.two() + r.two();
            if (!answer) return found;
            for (int i = 0; i < questions; i++) { r.name(); r.two(); r.two(); }
            for (int i = 0; i < records; i++) {
                String name = r.name();
                int type = r.two(), kind = r.two() & 0x7fff;   // the top bit only says "replace what you knew"
                r.two(); r.two();                              // how long it is good for: asked fresh each time anyway
                int size = r.two();
                byte[] data = r.bytes(size);
                if (type == A && kind == IN && size == 4 && names.contains(name)) found.add(InetAddress.getByAddress(data));
            }
        } catch (IOException e) {
            // a broken message: what was read before the break still counts, since nothing here is believed unproved
        }
        return found;
    }

    private static void two(ByteArrayOutputStream out, int v) { out.write(v >> 8); out.write(v); }

    /** Reads a DNS message, never past its end. */
    private static final class Reader {
        private final byte[] b;
        private final int length;
        private int at;
        Reader(byte[] b, int length) { this.b = b; this.length = Math.min(length, b.length); }

        int one(int i) throws IOException { if (i < 0 || i >= length) throw new IOException("the message ends early"); return b[i] & 0xff; }
        int two() throws IOException { int v = one(at) << 8 | one(at + 1); at += 2; return v; }
        byte[] bytes(int n) throws IOException {
            if (n > length - at) throw new IOException("the message ends early");
            byte[] part = java.util.Arrays.copyOfRange(b, at, at + n);
            at += n;
            return part;
        }

        /** A name, in small letters. It may point back to an earlier one; at most 20 times, so a circle ends. */
        String name() throws IOException {
            StringBuilder s = new StringBuilder();
            int i = at, jumps = 0, end = -1;
            while (true) {
                int n = one(i);
                if (n == 0) { i++; break; }
                if ((n & 0xc0) == 0xc0) {
                    if (++jumps > 20) throw new IOException("the name goes in a circle");
                    int to = (n & 0x3f) << 8 | one(i + 1);
                    if (end < 0) end = i + 2;
                    i = to;
                    continue;
                }
                if ((n & 0xc0) != 0 || s.length() + n > 255) throw new IOException("not a name");
                one(i + n);   // all of it is there
                if (s.length() > 0) s.append('.');
                s.append(new String(b, i + 1, n, StandardCharsets.UTF_8));
                i += n + 1;
            }
            at = end < 0 ? i : end;
            return s.toString().toLowerCase(Locale.ROOT);
        }
    }
}
