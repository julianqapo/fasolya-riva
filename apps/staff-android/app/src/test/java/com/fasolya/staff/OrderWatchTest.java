// apps/staff-android/.../OrderWatchTest.java — a tablet rings for what is new, once, and for nothing else (OrderWatch, LiveLine), against a real
// encrypted door on this computer (TestShop).
package com.fasolya.staff;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import java.net.InetAddress;
import java.net.Socket;
import java.nio.charset.StandardCharsets;
import java.time.Instant;
import java.util.Base64;
import java.util.Collections;
import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;

public class OrderWatchTest {
    static final String LOGIN = login(1_800_000_000L, 1_800_000_000L + 12 * 3600);
    private static final String A = "0a1b0000-0000-4000-8000-00000000000a", B = "0a1b0000-0000-4000-8000-00000000000b";

    private final BlockingQueue<String> rang = new LinkedBlockingQueue<>();
    private final BlockingQueue<String> state = new LinkedBlockingQueue<>();
    private volatile String kept;
    private TestShop shop;
    private OrderWatch watch;

    static String login(long iat, long exp) {
        return "e30." + Base64.getUrlEncoder().withoutPadding().encodeToString(("{\"iat\":" + iat + ",\"exp\":" + exp + ",\"id_business\":1}").getBytes(StandardCharsets.UTF_8)) + ".c2ln";
    }

    @Before public void open() throws Exception {
        TestPc.certificate("ours", "localhost", "ca", "-1d", 90);
        TestPc.certificate("another", "adam.local.fasolya.com", "ca", "-1d", 90);
        shop = new TestShop("ours");
    }
    @After public void shut() { if (watch != null) watch.close(); shop.close(); }

    private OrderWatch.Pace quick() {
        OrderWatch.Pace p = new OrderWatch.Pace();
        p.beat = 200; p.silent = 700; p.answer = 300; p.steady = 0; p.settle = 60; p.steps = 60_000; p.again = 200; p.first = 50; p.most = 400;
        return p;
    }
    private void start(OrderWatch.Pace pace, String login, long got) throws Exception {
        ShopFinder f = new ShopFinder("localhost", shop.port, TestPc.trust(), Socket::new, new ShopFinder.Saved() {
            @Override public String read() { return "127.0.0.1"; }
            @Override public void write(String a) { }
        }, Collections.singletonList(() -> Collections.singletonList(InetAddress.getByName("127.0.0.1"))), () -> System.nanoTime() / 1_000_000);
        watch = new OrderWatch(f, TestPc.trust(), "localhost", shop.port, login, got, new OrderWatch.Ear() {
            @Override public void newOrder(String key, String type, int dishes) { rang.add(key + " " + type + " " + dishes); }
            @Override public void ready(String key, String type, long bill) { rang.add(key + " " + type + " " + bill); }
            @Override public void gone(String key) { rang.add("gone " + key); }
            @Override public void connected(boolean yes) { state.add(yes ? "connected" : "looking"); }
            @Override public void ended() { state.add("ended"); }
        }, new OrderWatch.Memory() {
            @Override public String read() { return kept; }
            @Override public void write(String seen) { kept = seen; }
        }, pace);
        OrderWatch w = watch;
        TestPc.daemon(w::run);
    }
    private void start() throws Exception { start(quick(), LOGIN, System.currentTimeMillis()); }

    private static String row(String group, String type) { return "{\"id\":7,\"order_group\":\"" + group + "\",\"order_type\":\"" + type + "\"}"; }
    private static String step(int id, String status, Instant since) {
        return "{\"id\":" + id + ",\"id_reservation\":" + (400 + id) + ",\"order_type\":\"delivery\",\"status\":\"" + status + "\",\"since\":\"" + since.toString().replace("Z", "+00:00") + "\",\"delivery_phone\":\"0770\"}";
    }
    private static String next(BlockingQueue<String> q) throws InterruptedException { return q.poll(5, TimeUnit.SECONDS); }
    private void quiet() throws InterruptedException { assertNull(rang.poll(500, TimeUnit.MILLISECONDS)); }
    /** Until the first look was answered: from then on what comes is new. */
    private void looked() throws InterruptedException {
        asked("steps ");
        Thread.sleep(150);
    }

    /** Waits for this question, at most 5 seconds ("I'm here" comes all the time). */
    private void asked(String start) throws InterruptedException {
        for (long end = System.nanoTime() + 5_000_000_000L; System.nanoTime() < end; ) if (String.valueOf(shop.asked.poll(100, TimeUnit.MILLISECONDS)).startsWith(start)) return;
        throw new AssertionError("never asked: " + start);
    }

    @Test public void aNewOrderRingsOnceAndItsNoticeGoesWhenItIsAnswered() throws Exception {
        shop.waiting = "[" + row(A, "takeaway") + "]";             // it waits already: it is on the screen
        start();
        assertEquals("connected", next(state));
        looked();
        quiet();
        shop.waiting = "[" + row(B, "delivery") + "," + row(B, "delivery") + "," + row(A, "takeaway") + "]";
        shop.changed("reservation_order_pending");
        shop.changed("reservation_order_pending");
        assertEquals("new:" + B + " delivery 2", next(rang));
        shop.changed("reservation_order_pending");
        quiet();
        shop.waiting = "[" + row(A, "takeaway") + "]";
        shop.changed("reservation_order_pending");
        assertEquals("gone new:" + B, next(rang));
        quiet();
    }

    @Test public void itAsksOnlyForWhatItNeedsAsThePersonSignedIn() throws Exception {
        start();
        assertEquals("live", next(shop.asked));
        String join = next(shop.asked);
        assertTrue(join, join.contains("\"table\":\"reservation_order_pending\"") && join.contains("\"table\":\"order_status\"") && join.contains(LOGIN));
        String waiting = next(shop.asked), steps = next(shop.asked);
        assertTrue(waiting, waiting.startsWith("waiting GET /rest/v1/reservation_order_pending?select=id,order_group,order_type&status=eq.pending&is_gift_wish=eq.false&order=id.desc&limit=100 ") && waiting.endsWith("+login"));
        assertTrue(steps, steps.contains("{\"p_sort\":\"bill\",\"p_descending\":true,\"p_offset\":0}") && steps.endsWith("+login"));
    }

    @Test public void anOrderTheKitchenFinishedRingsUnlessItIsOldNews() throws Exception {
        shop.clock = Instant.parse("2026-01-01T10:00:00Z");        // the PC's clock is far from this computer's: only its own counts
        start();
        looked();
        shop.steps = "[" + step(1, "done", Instant.parse("2026-01-01T09:58:00Z")) + "," + step(2, "preparing", Instant.parse("2026-01-01T09:59:00Z")) + "," + step(3, "done", Instant.parse("2026-01-01T09:20:00Z")) + "]";
        shop.changed("order_status");
        assertEquals("ready:1 delivery 401", next(rang));
        quiet();
        shop.steps = "[" + step(1, "shipping", Instant.parse("2026-01-01T10:00:00Z")) + "]";
        shop.changed("order_status");
        assertEquals("gone ready:1", next(rang));
    }

    /** The shop PC answers 50 at a time, newest bill first: an old order far down the list rings too, and its notice stays. */
    @Test public void aFinishedOrderPastTheFirstFiftyRingsToo() throws Exception {
        shop.clock = Instant.parse("2026-01-01T10:00:00Z");
        Instant now = Instant.parse("2026-01-01T09:59:00Z");
        StringBuilder busy = new StringBuilder("[");
        for (int id = 160; id >= 101; id--) busy.append(step(id, "preparing", now)).append(',');
        start();
        looked();
        shop.steps = busy + step(1, "done", now) + "]";            // 61 on their way, the finished one last
        shop.changed("order_status");
        assertEquals("ready:1 delivery 401", next(rang));
        shop.changed("order_status");
        quiet();                                                   // still there: its notice is not taken away
        asked("steps POST /rest/v1/rpc/list_app_orders HTTP/1.1 {\"p_sort\":\"bill\",\"p_descending\":true,\"p_offset\":49}");
    }

    /** An order is handed over between the two reads: every row moves up one place, and the 51st would be read by neither page. */
    @Test public void aListThatMovedBetweenTwoReadsTakesNoNoticeAway() throws Exception {
        shop.clock = Instant.parse("2026-01-01T10:00:00Z");
        Instant now = Instant.parse("2026-01-01T09:59:00Z");
        StringBuilder top = new StringBuilder(), rest = new StringBuilder();
        for (int id = 159; id >= 111; id--) top.append(step(id, "preparing", now)).append(',');
        for (int id = 110; id >= 101; id--) rest.append(',').append(step(id, "preparing", now));
        String after = top + step(1, "done", now) + rest;         // 60 on their way, the finished one 50th
        start();
        looked();
        shop.steps = "[" + step(160, "preparing", now) + "," + after + "]";   // 61, the finished one 51st
        shop.changed("order_status");
        assertEquals("ready:1 delivery 401", next(rang));
        shop.stepsNext = "[" + after + "]";                        // order 160 leaves right after the first page was answered
        shop.changed("order_status");
        quiet();                                                   // the finished one still waits: its notice stays
        shop.changed("order_status");
        quiet();
    }

    @Test public void whatCameWhileTheConnectionWasAwayRingsAfterItComesBack() throws Exception {
        start();
        looked();
        shop.waiting = "[" + row(A, "takeaway") + "]";
        shop.drop();
        assertEquals("new:" + A + " takeaway 1", next(rang));
        assertEquals("connected", next(state)); assertEquals("looking", next(state)); assertEquals("connected", next(state));
    }

    @Test public void theAppStartedAgainDoesNotRingTwice() throws Exception {
        start();
        looked();
        shop.waiting = "[" + row(A, "takeaway") + "]";
        shop.changed("reservation_order_pending");
        assertEquals("new:" + A + " takeaway 1", next(rang));
        watch.close();
        shop.waiting = "[" + row(A, "takeaway") + "," + row(B, "takeaway") + "]";   // Android ended the app; meanwhile another came
        start();
        assertEquals("new:" + B + " takeaway 1", next(rang));
        quiet();
    }

    @Test public void aShopPcThatWentSilentIsLeftAndLookedForAgain() throws Exception {
        start();
        assertEquals("connected", next(state));
        shop.mute = true;
        assertEquals("looking", next(state));
        shop.mute = false;
        assertEquals("connected", next(state));
    }

    @Test public void anotherNetworkIsNoticedAtOnce() throws Exception {
        OrderWatch.Pace p = quick();
        p.beat = 60_000; p.silent = 600_000;                       // only the change of network can tell
        start(p, LOGIN, System.currentTimeMillis());
        assertEquals("connected", next(state));
        watch.networkChanged();
        assertNull("it still answers: it stays", state.poll(700, TimeUnit.MILLISECONDS));
        shop.mute = true;
        watch.networkChanged();
        assertEquals("looking", next(state));
    }

    @Test public void theLoginsEndIsSaidAndNothingIsAskedAfterIt() throws Exception {
        shop.join = "LOGIN_AGAIN";
        start();
        assertEquals("ended", next(state));
        shop.asked.clear();
        assertNull(shop.asked.poll(600, TimeUnit.MILLISECONDS));
    }

    @Test public void aPersonSwitchedOffHearsNothingMore() throws Exception {
        start();
        assertEquals("connected", next(state));
        looked();
        shop.stepsStatus = 401;
        shop.tell("[\"1\",null,\"realtime:alerts\",\"phx_close\",{}]");
        assertEquals("ended", next(state));
        shop.stepsStatus = 200; shop.waitingStatus = 400;          // STAFF_INACTIVE, said by the database
        start();
        for (String s; !"ended".equals(s = next(state)); ) assertTrue(s, s != null);
    }

    @Test public void twelveHoursAreCountedOnThisDevice() throws Exception {
        assertEquals(12 * 3600_000L, OrderWatch.life(LOGIN));
        assertEquals(12 * 3600_000L, OrderWatch.life(login(0, 99_999_999)));
        for (String bad : new String[] {"a.b.c", login(5, 1), "e30.e30.x", "e30.W10.x"}) assertEquals(bad, 0, OrderWatch.life(bad));
        start(quick(), LOGIN, System.currentTimeMillis() - 12 * 3600_000L - 1);
        assertEquals("ended", next(state));
        assertTrue(shop.asked.isEmpty());
        assertTrue(OrderWatch.isLogin(LOGIN));
        for (String bad : new String[] {null, "", "a.b", "a.b.c.d", "a.b.c\"}", "a.b.c\r\nX: 1"}) assertFalse(String.valueOf(bad), OrderWatch.isLogin(bad));
    }

    @Test public void noAnswerIsAskedAgainAndNoPermissionIsNot() throws Exception {
        shop.waitingStatus = 503;                                  // the shop has no internet: the cloud holds the orders
        shop.stepsStatus = 403;
        start();
        looked();
        shop.waiting = "[" + row(A, "takeaway") + "]";
        shop.waitingStatus = 200;
        asked("waiting ");
        quiet();                                                   // the first answer: what waits then is not new
        shop.changed("order_status");
        for (long end = System.nanoTime() + 600_000_000L; System.nanoTime() < end; ) assertFalse(String.valueOf(shop.asked.poll(50, TimeUnit.MILLISECONDS)).startsWith("steps "));
    }

    @Test public void garbageEndsNothingButItsOwnConnection() throws Exception {
        start();
        looked();
        assertEquals("connected", next(state));
        for (String s : new String[] {"", "x", "[]", "{}", "[1,2,3,4,5]", "[null,null,\"realtime:alerts\",\"postgres_changes\",7]", "[null,null,\"realtime:alerts\",\"postgres_changes\",{\"data\":{\"table\":\"+over\"}}]",
            "[null,null,\"realtime:alerts\",\"postgres_changes\",{\"data\":{\"table\":\"staff\"}}]", "[null,null,\"other\",\"phx_close\",{}]"}) shop.tell(s);
        shop.raw(130, new byte[] {1, 2, 3});                        // not text
        shop.raw(137, "hi".getBytes(StandardCharsets.UTF_8));       // a knock: answered
        asked("pong hi");
        String half = "[null,null,\"realtime:alerts\",\"postgres_changes\",{\"data\":{\"table\":\"reservation_order_pending\"}}]";
        shop.waiting = "[7,null,\"x\",{\"order_group\":5},{\"order_group\":\"../x\"}," + row(A, "takeaway") + "]";
        shop.raw(1, half.substring(0, 30).getBytes(StandardCharsets.UTF_8));   // one message in two pieces
        shop.raw(128, half.substring(30).getBytes(StandardCharsets.UTF_8));
        assertEquals("new:" + A + " takeaway 1", next(rang));
        assertTrue("still the same connection", state.isEmpty());
        shop.raw(129, new byte[(1 << 20) + 1]);                     // far too long: this connection is left
        assertEquals("looking", next(state));
        assertEquals("connected", next(state));
        shop.waiting = "<html>";
        shop.changed("reservation_order_pending");
        quiet();
        shop.waiting = "[" + row(A, "takeaway") + "," + row(B, "on_site") + "]";
        assertEquals("new:" + B + " on_site 1", next(rang));        // asked again by itself
    }

    @Test public void theLoginIsNeverSentToAnotherMachine() throws Exception {
        shop.close();
        shop = new TestShop("another");
        start();
        assertEquals("looking", next(state));
        Thread.sleep(300);
        assertTrue(shop.asked.isEmpty());
    }
}
