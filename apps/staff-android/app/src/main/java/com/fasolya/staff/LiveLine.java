// apps/staff-android/.../LiveLine.java — the live connection to the shop PC, for the alerts (owner, 2026-12-22: "option one", the app stays
// connected to the shop PC by itself, so a tablet rings with its screen off and with no internet). It speaks what the staff app's own
// page speaks (shop-pc/server/src/tablets/live.ts): a WebSocket at /realtime/v1/websocket, messages [join_ref, ref, topic, event, payload].
//   - It hears only that a table changed, never a row; OrderWatch then asks what is new.
//   - Encrypted up to the shop PC, which proves its name again here (like ShopFinder): the login is sent on nothing else.
//   - One thread reads and puts each event in a line; the watcher takes them out, waiting as long as it likes. Why not a time limit on the
//     reading itself: one that runs out in the middle of a message loses its first half.
//   - Everything that arrives is checked (NOTHING STOPS THE PROGRAM, CLAUDE.md section 9): too long, broken or strange ends this
//     connection, and the watcher makes a new one.
// Plain Java, no Android in it (OrderWatchTest).
package com.fasolya.staff;

import java.io.BufferedInputStream;
import java.io.ByteArrayOutputStream;
import java.io.Closeable;
import java.io.EOFException;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.security.SecureRandom;
import java.util.Base64;
import java.util.Locale;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;

final class LiveLine implements Closeable {
    /** What next() answers: one of these words, or the name of a table that changed. */
    static final String JOINED = "+joined", LOGIN = "+login", OVER = "+over", WAKE = "+wake";
    static final int GREETING_MS = 10_000, MAX_HEAD = 8_192, MAX_MESSAGE = 1 << 20;
    private static final SecureRandom RANDOM = new SecureRandom();
    private static final String TOPIC = "realtime:alerts";

    private final Socket plain;       // under the encrypted one: closing it first never waits for the other side
    private final Socket line;
    private final InputStream in;
    private final OutputStream out;
    private final BlockingQueue<String> heard = new LinkedBlockingQueue<>();
    private volatile long lastHeard = System.nanoTime(), messages;
    private int ref;

    /** plain: a connection to the shop PC, not encrypted yet (ShopFinder.connect); closed here when anything goes wrong. */
    LiveLine(Socket plain, SSLSocketFactory tls, String host, int port) throws IOException {
        SSLSocket s = null;
        this.plain = plain;
        try {
            plain.setSoTimeout(GREETING_MS);
            s = (SSLSocket) tls.createSocket(plain, host, port, true);
            SSLParameters p = s.getSSLParameters();
            p.setEndpointIdentificationAlgorithm("HTTPS");   // the name on the certificate must be this shop's
            s.setSSLParameters(p);
            s.startHandshake();
            in = new BufferedInputStream(s.getInputStream());
            out = s.getOutputStream();
            greet(host);
            s.setSoTimeout(0);   // it may be quiet: the watcher looks at silentMs()
        } catch (IOException | RuntimeException e) {
            try { (s == null ? plain : s).close(); } catch (IOException again) { /* closed */ }
            throw e;
        }
        line = s;
        Thread t = new Thread(this::listen, "alerts-line");
        t.setDaemon(true);
        t.start();
    }

    private void greet(String host) throws IOException {
        byte[] k = new byte[16];
        RANDOM.nextBytes(k);
        String key = Base64.getEncoder().encodeToString(k);
        out.write(("GET /realtime/v1/websocket?vsn=2.0.0 HTTP/1.1\r\nHost: " + host + "\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: " + key
            + "\r\nSec-WebSocket-Version: 13\r\n\r\n").getBytes(StandardCharsets.ISO_8859_1));
        out.flush();
        ByteArrayOutputStream head = new ByteArrayOutputStream();
        for (int end = 0; end < 4; ) {
            int c = in.read();
            if (c < 0 || head.size() >= MAX_HEAD) throw new IOException("no live connection");
            head.write(c);
            end = c == (end % 2 == 0 ? '\r' : '\n') ? end + 1 : c == '\r' ? 1 : 0;
        }
        String said = head.toString("ISO-8859-1");
        if (!said.startsWith("HTTP/1.1 101 ") || !said.toLowerCase(Locale.ROOT).contains("\r\nsec-websocket-accept: " + accept(key).toLowerCase(Locale.ROOT) + "\r\n")) throw new IOException("no live connection");
    }

    static String accept(String key) {
        try {
            return Base64.getEncoder().encodeToString(MessageDigest.getInstance("SHA-1").digest((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").getBytes(StandardCharsets.ISO_8859_1)));
        } catch (NoSuchAlgorithmException e) { throw new IllegalStateException(e); }
    }

    /** Asks to hear about these tables. token: this device's login, already checked to be letters, digits and . _ - (OrderWatch). */
    void join(String token, String... tables) throws IOException {
        StringBuilder all = new StringBuilder();
        for (String t : tables) all.append(all.length() == 0 ? "" : ",").append("{\"event\":\"*\",\"schema\":\"public\",\"table\":\"").append(t).append("\"}");
        say("[\"1\",\"1\",\"" + TOPIC + "\",\"phx_join\",{\"config\":{\"postgres_changes\":[" + all + "]},\"access_token\":\"" + token + "\"}]");
    }

    /** "I'm here": the shop PC closes a connection it has not heard for 90 seconds, and its answer shows it is still there. */
    void beat() throws IOException { say("[null,\"b" + (++ref) + "\",\"phoenix\",\"heartbeat\",{}]"); }

    /** How long nothing has come from the shop PC. */
    long silentMs() { return TimeUnit.NANOSECONDS.toMillis(System.nanoTime() - lastHeard); }

    /** How many messages came; the same number later means that nothing did. */
    long messages() { return messages; }

    /** The next event, or null when none came in this time. */
    String next(long ms) throws InterruptedException { return heard.poll(Math.max(0, ms), TimeUnit.MILLISECONDS); }

    /** Wakes the watcher: the device changed networks. */
    void wake() { heard.add(WAKE); }

    private void listen() {
        try {
            ByteArrayOutputStream message = new ByteArrayOutputStream();
            boolean text = false;
            while (true) {
                int first = one(), second = one(), kind = first & 15;
                long size = second & 127;
                if (size == 126) size = one() << 8 | one();
                else if (size == 127) { size = 0; for (int n = 0; n < 8; n++) size = size << 8 | one(); }
                // the shop PC never hides its bytes (only the app does), and never sends anything this long
                if ((second & 128) != 0 || (first & 0x70) != 0 || size < 0 || size + message.size() > MAX_MESSAGE) throw new IOException("a strange message");
                byte[] b = new byte[(int) size];
                for (int n = 0; n < b.length; ) { int got = in.read(b, n, b.length - n); if (got < 0) throw new EOFException(); n += got; }
                lastHeard = System.nanoTime();
                messages = messages + 1;
                if (kind == 8) break;
                if (kind == 9) { send(10, b); continue; }
                if (kind > 2) continue;                      // an answer to a knock we did not make
                if (kind != 0) { message.reset(); text = kind == 1; }
                message.write(b, 0, b.length);
                if ((first & 128) == 0) continue;            // more of it comes
                if (text) read(message.toString("UTF-8"));
                message.reset();
            }
        } catch (IOException | RuntimeException e) {
            // broken off: said below
        } finally {
            heard.add(OVER);
            close();
        }
    }

    private void read(String message) {
        Object m;
        try { m = Json.read(message); } catch (IllegalArgumentException e) { return; }
        if (!TOPIC.equals(Json.at(m, 2))) return;            // an answer to beat()
        Object event = Json.at(m, 3), said = Json.at(m, 4);
        if ("phx_reply".equals(event) && "1".equals(Json.at(m, 1))) {
            if ("ok".equals(Json.at(said, "status"))) heard.add(JOINED);
            else heard.add("LOGIN_AGAIN".equals(Json.at(said, "response", "reason")) ? LOGIN : OVER);
        } else if ("phx_close".equals(event) || "phx_error".equals(event)) heard.add(OVER);
        else if ("postgres_changes".equals(event)) {
            Object table = Json.at(said, "data", "table");
            if (table instanceof String && !((String) table).startsWith("+")) heard.add((String) table);
        }
    }

    private int one() throws IOException { int c = in.read(); if (c < 0) throw new EOFException(); return c; }

    private void say(String text) throws IOException { send(1, text.getBytes(StandardCharsets.UTF_8)); }

    /** One whole message, its bytes hidden with a random key as every WebSocket client must. */
    private synchronized void send(int kind, byte[] b) throws IOException {
        ByteArrayOutputStream f = new ByteArrayOutputStream(b.length + 14);
        f.write(128 | kind);
        if (b.length < 126) f.write(128 | b.length);
        else if (b.length < 65_536) { f.write(128 | 126); f.write(b.length >> 8); f.write(b.length); }
        else throw new IOException("too long to send");
        byte[] mask = new byte[4];
        RANDOM.nextBytes(mask);
        f.write(mask, 0, 4);
        for (int n = 0; n < b.length; n++) f.write(b[n] ^ mask[n & 3]);
        out.write(f.toByteArray());
        out.flush();
    }

    @Override public void close() {
        for (Socket s : new Socket[] {plain, line}) try { s.close(); } catch (IOException e) { /* closed */ }
    }
}
