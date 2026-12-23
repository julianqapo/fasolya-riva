// apps/staff-android/.../OrderWatch.java — what rings on this device while its screen is off (owner, 2026-12-22): a new online order waiting for an
// answer, and an app order the kitchen finished. The same two a staff device gets as a push (sql/RULES.md: PUSH RULE point 6), but heard from
// the shop PC itself. AlertService runs it and makes the sound; this decides.
//   - It stays connected (LiveLine). A table changed: it asks the shop PC, as the person signed in here, what is waiting now, and rings for
//     what it has not seen. So nothing is lost while the Wi-Fi was away: it asks again after every reconnection.
//   - What it saw is kept on the device (Memory). Why: Android may end the app and start it again; the same order must not ring twice.
//     Turned on for the first time, what waits already does not ring: it is on the screen.
//   - An order answered on another tablet takes its notice away here (gone).
//   - A dish list is never read, nor a name, phone or address: only how many dishes, and of which kind.
//   - The login ends after 12 hours, or when the person is switched off (STAFF TOKEN RULE): then it stops and says so (ended). Its end is
//     counted from when this device got it, never by comparing two clocks: a tablet's own may be a day wrong.
// Plain Java, no Android in it, so it is tested on any computer against a real encrypted connection (OrderWatchTest).
package com.fasolya.staff;

import java.io.ByteArrayOutputStream;
import java.io.Closeable;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetSocketAddress;
import java.net.Proxy;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.time.DateTimeException;
import java.time.OffsetDateTime;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Base64;
import java.util.HashSet;
import java.util.LinkedHashMap;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import javax.net.ssl.HttpsURLConnection;
import javax.net.ssl.SSLSocketFactory;

final class OrderWatch implements Closeable {
    /** The two kinds. key: this order's own name on the device ("new:<its group>", "ready:<its id>"). */
    interface Ear {
        void newOrder(String key, String type, int dishes);
        void ready(String key, String type, long bill);
        void gone(String key);
        /** Whether the shop PC hears us now: the small permanent notice says it. */
        void connected(boolean yes);
        /** The login is over; nothing more rings until someone logs in on this device. */
        void ended();
    }
    interface Memory { String read(); void write(String seen); }

    static final class Ended extends Exception { private static final long serialVersionUID = 1L; }

    static final String WAITING = "reservation_order_pending", STEPS = "order_status";
    static final int ROWS = 100, PAGES = 20, REMEMBER = 500, MAX_ANSWER = 1 << 20;
    private static final long LATE_MS = 30 * 60_000;     // a step older than this is old news (PUSH RULE point 4)

    /** Its times, shorter in the tests. */
    static final class Pace {
        long beat = 25_000, silent = 65_000, answer = 8_000, steady = 30_000, settle = 300, steps = 120_000, again = 60_000, first = 1_000, most = 60_000;
    }

    private final ShopFinder finder;
    private final SSLSocketFactory tls;
    private final String host, token;
    private final int port;
    private final Ear ear;
    private final Memory memory;
    private final Pace pace;
    private final long lifeEnds;                         // by this device's own clock
    private final ShopProxy door;                        // the reads go through it, to the address ShopFinder proved
    private final Object bell = new Object();
    private Set<String> seen;                            // null: nothing yet, so what waits now is not new
    private final Set<String> rung = new HashSet<>();    // the notices that may be showing
    private volatile boolean closed;
    private volatile LiveLine line;
    private boolean poked;
    private boolean noSteps;                             // this person may not see them: not asked again (each refusal is a row in the developer's log)

    /** got: when this device was given the login (System.currentTimeMillis then). */
    OrderWatch(ShopFinder finder, SSLSocketFactory tls, String host, int port, String token, long got, Ear ear, Memory memory, Pace pace) throws IOException {
        this.finder = finder; this.tls = tls; this.host = host; this.port = port; this.token = token; this.ear = ear; this.memory = memory; this.pace = pace;
        this.lifeEnds = got + life(token);
        String kept = memory.read();
        if (kept != null) {
            seen = new LinkedHashSet<>(Arrays.asList(kept.split("\n")));
            seen.remove("");
            rung.addAll(seen);
        }
        this.door = new ShopProxy(host, port, finder::connect);
    }

    /** A login as the shop PC signs it: three parts of letters, digits, - and _. Anything else is never sent anywhere. */
    static boolean isLogin(String token) { return token != null && token.length() < 8_192 && token.matches("[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+"); }

    /** How long this login lasts from its start, at most 12 hours. */
    static long life(String token) {
        try {
            Object c = Json.read(new String(Base64.getUrlDecoder().decode(token.split("\\.")[1]), StandardCharsets.UTF_8));
            double s = (Double) Json.at(c, "exp") - (Double) Json.at(c, "iat");
            return (long) (Math.max(0, Math.min(s, 12 * 3600)) * 1000);
        } catch (RuntimeException e) { return 0; }
    }

    /** Until closed, or the login is over. On a thread of its own. */
    void run() {
        long wait = pace.first;
        try {
            while (!closed) {
                if (System.currentTimeMillis() > lifeEnds) throw new Ended();
                boolean worked = false;
                try { worked = stay(); } catch (IOException | RuntimeException e) { /* the connection is over: a new one below */ }
                if (closed) return;
                ear.connected(false);
                if (worked) wait = pace.first;
                if (nap(wait)) wait = pace.first; else wait = Math.min(wait * 2, pace.most);
            }
        } catch (Ended e) {
            if (!closed) ear.ended();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } finally { close(); }
    }

    /** One connection, for as long as it holds. True when it had worked for a while (one that breaks at once is not tried every second). */
    private boolean stay() throws IOException, InterruptedException, Ended {
        boolean joined = false, orders = false, steps = false;
        long since = 0, before = 0, check = Long.MAX_VALUE;
        try (LiveLine l = new LiveLine(finder.connect(), tls, host, port)) {
            line = l;
            if (closed) return false;
            l.join(token, WAITING, STEPS);
            long now = ms(), beat = now + pace.beat, look = Long.MAX_VALUE, slow = now + pace.steps;
            while (!closed) {
                now = ms();
                if (now >= check) {                                    // the network changed, and nothing was answered since
                    if (l.messages() == before) return true;
                    check = Long.MAX_VALUE;
                }
                if (now >= beat) {
                    if (l.silentMs() > pace.silent) break;             // it went without a word (the PC was switched off, the Wi-Fi changed)
                    if (System.currentTimeMillis() > lifeEnds) throw new Ended();
                    l.beat();
                    beat = now + pace.beat;
                }
                if (joined && now >= slow) { steps = true; look = Math.min(look, now); slow = now + pace.steps; }   // in cloud mode the shop PC does not say when a step changed
                if (now >= look) {
                    if (orders) orders = !lookOrders();
                    if (steps) steps = !lookSteps();
                    look = orders || steps ? ms() + pace.again : Long.MAX_VALUE;   // no answer (the PC itself has no internet): asked again
                    continue;
                }
                String event = l.next(Math.min(Math.min(beat, check), Math.min(slow, look)) - now);
                if (event == null) continue;
                if (event.equals(LiveLine.LOGIN)) throw new Ended();
                if (event.equals(LiveLine.OVER)) {
                    // closed by the shop PC: it may be this login's end. Asked once; an answer means it was only the connection
                    if (joined) lookSteps();
                    break;
                }
                if (event.equals(LiveLine.WAKE)) { before = l.messages(); l.beat(); check = ms() + pace.answer; continue; }
                if (event.equals(LiveLine.JOINED)) { joined = true; since = ms(); orders = true; steps = true; look = ms(); ear.connected(true); continue; }
                if (event.equals(WAITING)) orders = true; else if (event.equals(STEPS)) steps = true; else continue;
                look = Math.min(look, ms() + pace.settle);             // an order of six dishes says so six times
            }
            return joined && ms() - since > pace.steady;
        } finally { line = null; }
    }

    /** The orders waiting for an answer, as the Online orders page lists them (a wish is not one). False: no answer. */
    private boolean lookOrders() throws Ended {
        Object rows;
        try {
            rows = ask("GET", "/rest/v1/" + WAITING + "?select=id,order_group,order_type&status=eq.pending&is_gift_wish=eq.false&order=id.desc&limit=" + ROWS, null);
        } catch (IOException | IllegalArgumentException e) { return false; }
        if (!(rows instanceof List)) return false;
        Map<String, Integer> dishes = new LinkedHashMap<>();
        Map<String, String> types = new LinkedHashMap<>();
        for (Object r : (List<?>) rows) {
            Object group = Json.at(r, "order_group"), type = Json.at(r, "order_type");
            if (!(group instanceof String) || !((String) group).matches("[0-9a-fA-F-]{1,64}")) continue;
            String key = "new:" + group;
            dishes.merge(key, 1, Integer::sum);
            types.put(key, String.valueOf(type));
        }
        settle("new:", dishes.keySet(), ((List<?>) rows).size() < ROWS, key -> ear.newOrder(key, types.get(key), dishes.get(key)));
        return true;
    }

    /** The app's orders the kitchen finished in the last half hour, still waiting to be handed over. The shop PC answers 50 at a time
     *  (list_app_orders), so every page is read. Why: by the first page alone, with more than 50 on their way, a finished one further
     *  down never rang, and the notice of one that had rung was taken away. Each next page begins with the last row already read:
     *  when that is another row now, the list moved between the two reads (an order was handed over) and a row may have been
     *  skipped, so this look only rings and takes no notice away; the change that moved it brings the next look. The same past
     *  PAGES pages. */
    private boolean lookSteps() throws Ended {
        if (noSteps) return true;
        Map<String, Object> ready = new LinkedHashMap<>();
        boolean whole = false;
        try {
            Object last = null;
            for (int offset = 0, page = 0; !whole && page < PAGES; page++) {
                int from = Math.max(offset - 1, 0);
                Object said = ask("POST", "/rest/v1/rpc/list_app_orders", "{\"p_sort\":\"bill\",\"p_descending\":true,\"p_offset\":" + from + "}");
                List<?> rows = Json.list(Json.at(said, "rows"));
                if (offset > 0 && (rows.isEmpty() || !java.util.Objects.equals(Json.at(rows.get(0), "id"), last))) break;
                for (Object r : rows) {
                    Object id = Json.at(r, "id"), bill = Json.at(r, "id_reservation");
                    if (!"done".equals(Json.at(r, "status")) || !(id instanceof Double) || !(bill instanceof Double) || old(Json.at(r, "since"))) continue;
                    ready.put("ready:" + ((Double) id).longValue(), r);
                }
                if (!rows.isEmpty()) last = Json.at(rows.get(rows.size() - 1), "id");
                offset = from + rows.size();
                Object total = Json.at(said, "total");
                whole = rows.isEmpty() || !(total instanceof Double) || offset >= (Double) total;
            }
        } catch (IOException | IllegalArgumentException e) { return false; }
        settle("ready:", ready.keySet(), whole, key -> ear.ready(key, String.valueOf(Json.at(ready.get(key), "order_type")), ((Double) Json.at(ready.get(key), "id_reservation")).longValue()));
        return true;
    }

    private long pcNow;   // the shop PC's own clock, from its last answer: the times it writes are compared with nothing else
    private boolean old(Object since) {
        try { return pcNow - OffsetDateTime.parse(String.valueOf(since)).toInstant().toEpochMilli() > LATE_MS; } catch (DateTimeException e) { return true; }
    }

    private interface Ring { void now(String key); }

    /** Rings for each one never seen, and takes away the notices of those not there any more. whole: the list was not cut off. */
    private void settle(String kind, Set<String> there, boolean whole, Ring ring) {
        boolean first = seen == null || !seen.contains(kind);
        if (seen == null) seen = new LinkedHashSet<>();
        boolean changed = seen.add(kind);
        List<String> fresh = new ArrayList<>();
        for (String key : there) if (seen.add(key)) { changed = true; if (!first) fresh.add(key); }
        // remembered before it rings: a crash in between loses one sound, never repeats it at every start
        if (changed) {
            for (java.util.Iterator<String> i = seen.iterator(); seen.size() > REMEMBER && i.hasNext(); ) { String k = i.next(); if (!k.endsWith(":") && !there.contains(k)) i.remove(); }
            memory.write(String.join("\n", seen));
        }
        for (String key : fresh) { rung.add(key); ring.now(key); }
        if (whole) for (String key : new ArrayList<>(rung)) if (key.startsWith(kind) && !key.equals(kind) && !there.contains(key)) { rung.remove(key); ear.gone(key); }
    }

    /** One question to the shop PC with this device's login. Ended: it says the login is over. */
    private Object ask(String how, String path, String body) throws IOException, Ended {
        HttpsURLConnection c = (HttpsURLConnection) new URL("https://" + host + (port == 443 ? "" : ":" + port) + path)
            .openConnection(new Proxy(Proxy.Type.HTTP, new InetSocketAddress("127.0.0.1", door.port())));
        try {
            c.setSSLSocketFactory(tls);
            c.setConnectTimeout(10_000);
            c.setReadTimeout(15_000);
            c.setInstanceFollowRedirects(false);
            c.setUseCaches(false);
            c.setRequestMethod(how);
            c.setRequestProperty("Authorization", "Bearer " + token);
            c.setRequestProperty("apikey", "shop-pc");
            c.setRequestProperty("Accept", "application/json");
            if (body != null) {
                c.setDoOutput(true);
                c.setRequestProperty("Content-Type", "application/json");
                try (OutputStream out = c.getOutputStream()) { out.write(body.getBytes(StandardCharsets.UTF_8)); }
            }
            int status = c.getResponseCode();
            String text = text(status < 400 ? c.getInputStream() : c.getErrorStream());
            if (status == 401 || status >= 400 && text.matches("(?s).*\\b(LOGIN_AGAIN|STAFF_INACTIVE|BUSINESS_CLOSED)\\b.*")) throw new Ended();
            if (status >= 400 && text.contains("NO_PERMISSION")) { noSteps = true; return null; }   // this person does not handle app orders: nothing is theirs
            if (status != 200) throw new IOException("the shop PC answered " + status);
            pcNow = c.getDate() > 0 ? c.getDate() : System.currentTimeMillis();
            return Json.read(text);
        } finally { c.disconnect(); }
    }

    private static String text(InputStream in) throws IOException {
        if (in == null) return "";
        try (InputStream it = in) {
            ByteArrayOutputStream all = new ByteArrayOutputStream();
            byte[] b = new byte[8_192];
            for (int n; (n = it.read(b)) >= 0; ) { all.write(b, 0, n); if (all.size() > MAX_ANSWER) throw new IOException("too long an answer"); }
            return all.toString("UTF-8");
        }
    }

    private static long ms() { return System.nanoTime() / 1_000_000; }

    /** Waits before the next try; true when woken because the network changed. */
    private boolean nap(long wait) throws InterruptedException {
        synchronized (bell) {
            long end = ms() + wait;
            for (long left; !closed && !poked && (left = end - ms()) > 0; ) bell.wait(left);
            boolean was = poked;
            poked = false;
            return was;
        }
    }

    /** The device joined, left or changed a network: the shop PC is looked for again at once, and a connection that died says so sooner. */
    void networkChanged() {
        finder.recheck();
        LiveLine l = line;
        if (l != null) l.wake();
        else synchronized (bell) { poked = true; bell.notifyAll(); }
    }

    /** Not from the window's own thread: Android refuses it the network, and closing a connection is network. */
    @Override public void close() {
        closed = true;
        LiveLine l = line;
        if (l != null) l.close();
        door.close();
        synchronized (bell) { bell.notifyAll(); }
    }
}
