// apps/staff-android/.../TestShop.java — a stand-in for the shop PC's answers to the alerts, on this computer: a real encrypted door that speaks
// its live connection (shop-pc/server/src/tablets/live.ts) and its two reads. Used by OrderWatchTest, which sets what it answers.
// It takes the certificates of TestPc.
package com.fasolya.staff;

import java.io.ByteArrayOutputStream;
import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.time.ZoneOffset;
import java.time.format.DateTimeFormatter;
import java.util.List;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.regex.Matcher;
import java.util.regex.Pattern;
import javax.net.ssl.SSLServerSocket;

final class TestShop implements Closeable {
    volatile String waiting = "[]", steps = "[]";                  // the rows it answers
    volatile int waitingStatus = 200, stepsStatus = 200;
    volatile String stepsNext;                                     // what its app orders become right after the next first page was answered
    volatile String join = "ok";                                   // or a refusal's reason
    volatile boolean mute;                                         // it stops answering "I'm here"
    volatile Instant clock = Instant.now();                        // the time it says it is
    final BlockingQueue<String> asked = new LinkedBlockingQueue<>();   // what it was asked, in order
    final List<OutputStream> live = new CopyOnWriteArrayList<>();
    final List<Socket> open = new CopyOnWriteArrayList<>();
    final int port;
    private final SSLServerSocket door;

    TestShop(String cert) throws Exception {
        door = TestPc.door(cert);
        port = door.getLocalPort();
        TestPc.daemon(() -> {
            while (!door.isClosed()) {
                try { Socket s = door.accept(); open.add(s); TestPc.daemon(() -> { try (Socket it = s) { talk(it); } catch (IOException | RuntimeException e) { /* the other side left */ } }); }
                catch (IOException e) { return; }
            }
        });
    }

    private void talk(Socket s) throws IOException {
        InputStream in = s.getInputStream();
        OutputStream out = s.getOutputStream();
        StringBuilder head = new StringBuilder();
        while (head.indexOf("\r\n\r\n") < 0) { int c = in.read(); if (c < 0) return; head.append((char) c); }
        String h = head.toString(), first = h.substring(0, h.indexOf("\r\n"));
        Matcher key = Pattern.compile("(?i)sec-websocket-key: (\\S+)").matcher(h);
        if (key.find()) {
            asked.add("live");
            out.write(("HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Accept: " + LiveLine.accept(key.group(1)) + "\r\n\r\n").getBytes(StandardCharsets.ISO_8859_1));
            out.flush();
            listen(in, out);
            return;
        }
        Matcher size = Pattern.compile("(?i)content-length: (\\d+)").matcher(h);
        String body = size.find() ? new String(in.readNBytes(Integer.parseInt(size.group(1))), StandardCharsets.UTF_8) : "";
        boolean steps = first.startsWith("POST /rest/v1/rpc/list_app_orders ");
        asked.add((steps ? "steps " : "waiting ") + first + " " + body + (h.contains("Authorization: Bearer " + OrderWatchTest.LOGIN) ? " +login" : " no login"));
        int status = steps ? stepsStatus : waitingStatus;
        String now = this.steps, next = stepsNext;
        if (steps && status == 200 && next != null && body.contains("\"p_offset\":0}")) { this.steps = next; stepsNext = null; }
        byte[] b = (status == 200 ? steps ? page(now, body) : waiting : "{\"code\":\"P0001\",\"message\":\"x\",\"details\":\"{\\\"code\\\":\\\"" + (status == 403 ? "NO_PERMISSION" : status == 400 ? "STAFF_INACTIVE" : "OTHER") + "\\\"}\"}").getBytes(StandardCharsets.UTF_8);
        out.write(("HTTP/1.1 " + status + " X\r\nDate: " + DateTimeFormatter.RFC_1123_DATE_TIME.format(clock.atZone(ZoneOffset.UTC)) + "\r\nContent-Type: application/json\r\nContent-Length: " + b.length + "\r\nConnection: close\r\n\r\n").getBytes(StandardCharsets.ISO_8859_1));
        out.write(b);
        out.flush();
    }

    /** As list_app_orders answers: 50 rows from p_offset on, and how many there are in all. */
    private static String page(String rows, String body) {
        List<String> all = new java.util.ArrayList<>();
        for (Matcher m = Pattern.compile("\\{[^{}]*\\}").matcher(rows); m.find(); ) all.add(m.group());
        Matcher from = Pattern.compile("\"p_offset\":(\\d+)").matcher(body);
        int offset = Math.min(from.find() ? Integer.parseInt(from.group(1)) : 0, all.size());
        return "{\"rows\":[" + String.join(",", all.subList(offset, Math.min(offset + 50, all.size()))) + "],\"total\":" + all.size() + "}";
    }

    private void listen(InputStream in, OutputStream out) throws IOException {
        while (true) {
            int kind = in.read() & 15, n = in.read();
            if (n < 0) return;
            if ((n & 128) == 0) throw new IOException("a client hides its bytes");
            n &= 127;
            if (n == 126) n = in.read() << 8 | in.read();
            byte[] mask = in.readNBytes(4), b = in.readNBytes(n);
            for (int i = 0; i < b.length; i++) b[i] ^= mask[i & 3];
            if (kind == 10) { asked.add("pong " + new String(b, StandardCharsets.UTF_8)); continue; }
            if (kind != 1) return;
            String m = new String(b, StandardCharsets.UTF_8);
            if (m.contains("heartbeat")) { asked.add("beat"); if (!mute) say(out, "[null,\"" + Json.at(Json.read(m), 1) + "\",\"phoenix\",\"phx_reply\",{\"status\":\"ok\",\"response\":{}}]"); continue; }
            asked.add("join " + m);
            if (join.equals("ok")) live.add(out);
            say(out, "[\"1\",\"1\",\"realtime:alerts\",\"phx_reply\",{\"status\":\"" + (join.equals("ok") ? "ok" : "error") + "\",\"response\":{\"reason\":\"" + join + "\"}}]");
        }
    }

    static void say(OutputStream out, String text) throws IOException { frame(out, 129, text.getBytes(StandardCharsets.UTF_8)); }
    static void frame(OutputStream out, int first, byte[] b) throws IOException {
        ByteArrayOutputStream f = new ByteArrayOutputStream();
        f.write(first);
        if (b.length < 126) f.write(b.length); else if (b.length < 65_536) { f.write(126); f.write(b.length >> 8); f.write(b.length); }
        else { f.write(127); for (int i = 7; i >= 0; i--) f.write((int) ((long) b.length >> (8 * i))); }
        f.write(b, 0, b.length);
        synchronized (out) { out.write(f.toByteArray()); out.flush(); }
    }

    void raw(int first, byte[] b) { for (OutputStream o : live) try { frame(o, first, b); } catch (IOException e) { live.remove(o); /* the app left it */ } }
    void tell(String text) { raw(129, text.getBytes(StandardCharsets.UTF_8)); }
    /** "This table changed", as live.ts sends it. */
    void changed(String table) {
        tell("[null,null,\"realtime:alerts\",\"postgres_changes\",{\"ids\":[1],\"data\":{\"schema\":\"public\",\"table\":\"" + table + "\",\"type\":\"INSERT\",\"record\":{},\"errors\":null}}]");
    }
    /** Every connection broken off, as when the Wi-Fi goes or the PC restarts. */
    void drop() { live.clear(); for (Socket s : open) try { s.close(); } catch (IOException e) { /* closed */ } open.clear(); }
    @Override public void close() { try { door.close(); } catch (IOException e) { /* closed */ } drop(); }
}
