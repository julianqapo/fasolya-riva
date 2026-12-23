// apps/staff-android/.../ShopProxy.java — the app's own door between its page and the shop PC (owner, 2026-12-22). The page opens
// https://<slug>.local.fasolya.com as always; Android's WebView is told to reach that one name through this door
// (MainActivity: ProxyController), and the door opens a connection to the address ShopFinder proved.
//   - It only passes the bytes on. The encryption goes from the page to the shop PC itself, and the page checks the PC's
//     certificate once more: this door never sees a password, an order or a login, and cannot weaken anything.
//   - Why a door and not a changed address: the page keeps its normal name, so its login, its offline copy and the certificate
//     all stay the same with and without internet. Example: Riva's internet drops at 9 pm; the tablet goes on in the same page,
//     nobody logs in again, and the unprotected emergency page is never opened.
//   - It listens on this device only (127.0.0.1), and leads to that one name and nowhere else. Why: any app on the tablet can
//     knock here; it gets nothing it could not reach by itself.
//   - NOTHING STOPS THE PROGRAM (CLAUDE.md section 9): a broken request ends that one connection, never the door.
// Plain Java, no Android in it, so it is tested on any computer (ShopProxyTest).
package com.fasolya.staff;

import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.ServerSocket;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.util.Locale;
import java.util.Set;
import java.util.concurrent.ConcurrentHashMap;

final class ShopProxy implements Closeable {
    /** Opens a connection to the shop PC (ShopFinder.connect). */
    interface Opener { Socket open() throws IOException; }

    static final int MAX_HEAD = 8_192, HEAD_MS = 10_000, MAX_OPEN = 128;

    private final String only;                 // "riva.local.fasolya.com:443"
    private final Opener opener;
    private final ServerSocket door;
    private final Set<Socket> open = ConcurrentHashMap.newKeySet();   // both sides of every connection, closed with the door

    ShopProxy(String host, int port, Opener opener) throws IOException {
        this.only = host + ":" + port;
        this.opener = opener;
        this.door = new ServerSocket(0, 50, InetAddress.getByAddress(new byte[] {127, 0, 0, 1}));
        thread("shop-door", this::accept);
    }

    int port() { return door.getLocalPort(); }

    private void accept() {
        while (!door.isClosed()) {
            try {
                Socket page = door.accept();
                if (open.size() >= MAX_OPEN * 2) { shut(page); continue; }
                thread("shop-line", () -> serve(page));
            } catch (IOException | RuntimeException | OutOfMemoryError e) {
                if (door.isClosed()) return;
                try { Thread.sleep(100); } catch (InterruptedException stop) { return; }   // e.g. too many files open: go on in a moment
            }
        }
    }

    private void serve(Socket page) {
        open.add(page);
        Socket pc = null;
        try {
            page.setTcpNoDelay(true);
            page.setSoTimeout(HEAD_MS);
            InputStream in = page.getInputStream();
            OutputStream out = page.getOutputStream();
            String head = head(in);
            if (head == null) { answer(out, "400 Bad Request"); return; }
            String[] first = head.split("\r\n", 2)[0].split(" ");
            if (first.length != 3 || !first[0].equals("CONNECT")) { answer(out, "405 Method Not Allowed"); return; }
            if (!first[1].toLowerCase(Locale.ROOT).equals(only)) { answer(out, "403 Forbidden"); return; }
            try { pc = opener.open(); } catch (IOException | RuntimeException e) { answer(out, "502 Bad Gateway"); return; }
            open.add(pc);
            if (door.isClosed()) return;   // the shop was changed while this one waited
            answer(out, "200 Connection Established");
            page.setSoTimeout(0);          // a live connection may be quiet for hours
            pass(page, pc);
        } catch (IOException | RuntimeException e) {
            // this one connection is over
        } finally {
            shut(page);
            if (pc != null) shut(pc);
        }
    }

    /** Both directions, each until its side has said everything; then the connection ends. */
    private void pass(Socket page, Socket pc) throws IOException {
        Thread back = thread("shop-line-back", () -> copy(pc, page));
        copy(page, pc);
        try { back.join(); } catch (InterruptedException e) { Thread.currentThread().interrupt(); }
    }

    private static void copy(Socket from, Socket to) {
        byte[] b = new byte[16_384];
        try {
            InputStream in = from.getInputStream();
            OutputStream out = to.getOutputStream();
            for (int n; (n = in.read(b)) >= 0; ) out.write(b, 0, n);
            to.shutdownOutput();           // this side is done; the other may still be answering
        } catch (IOException | RuntimeException e) {
            // a side broke off: the other direction must not wait for it for good
            closeQuietly(from);
            closeQuietly(to);
        }
    }

    /** The request's head, up to its empty line; null when it is too long, broken off or not text. */
    private static String head(InputStream in) throws IOException {
        byte[] b = new byte[MAX_HEAD];
        for (int n = 0; n < MAX_HEAD; ) {
            int c = in.read();
            if (c < 0) return null;
            b[n++] = (byte) c;
            if (n >= 4 && b[n - 1] == '\n' && b[n - 2] == '\r' && b[n - 3] == '\n' && b[n - 4] == '\r') {
                return new String(b, 0, n, StandardCharsets.ISO_8859_1);
            }
        }
        return null;
    }

    private static void answer(OutputStream out, String status) throws IOException {
        String end = status.startsWith("200") ? "\r\n\r\n" : "\r\nContent-Length: 0\r\nConnection: close\r\n\r\n";
        out.write(("HTTP/1.1 " + status + end).getBytes(StandardCharsets.ISO_8859_1));
        out.flush();
    }

    private void shut(Socket s) { open.remove(s); closeQuietly(s); }
    private static void closeQuietly(Closeable c) { try { c.close(); } catch (IOException e) { /* closed already */ } }

    private static Thread thread(String name, Runnable r) {
        Thread t = new Thread(r, name);
        t.setDaemon(true);
        t.start();
        return t;
    }

    /** Ends the door and every connection through it (another shop was chosen, or the app ends). */
    @Override public void close() {
        closeQuietly(door);
        for (Socket s : open) shut(s);
    }
}
