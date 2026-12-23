// apps/staff-android/.../ShopFinderTest.java — finding the shop PC (ShopFinder.java) against real encrypted servers on this computer
// (TestPc): the right PC, one that pretends, one that moved, one that is off, and an outage. The shop's network is played by a table:
// 192.168.1.<n> leads to the server put there, everything else answers nobody (so it runs on any computer).
package com.fasolya.staff;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.io.IOException;
import java.net.ConnectException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.net.SocketAddress;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicInteger;
import java.util.concurrent.atomic.AtomicLong;
import java.util.concurrent.atomic.AtomicReference;
import org.junit.After;
import org.junit.BeforeClass;
import org.junit.Test;

public class ShopFinderTest {
    private static final String HOST = "riva.local.fasolya.com";
    private final List<TestPc> pcs = new ArrayList<>();
    private final AtomicReference<String> saved = new AtomicReference<>();
    private final AtomicLong now = new AtomicLong(1_000_000);
    private final Map<InetAddress, TestPc> network = new ConcurrentHashMap<>();

    @BeforeClass public static void certificates() throws Exception {
        TestPc.certificate("riva", HOST, "ca", "-1d", 90);
        TestPc.certificate("adam", "adam.local.fasolya.com", "ca", "-1d", 90);
        TestPc.certificate("faked", HOST, null, "-1d", 90);           // the right name, but it signed itself
        TestPc.certificate("ended", HOST, "ca", "-100d", 90);
    }
    @After public void off() { for (TestPc p : pcs) p.close(); }

    /** A PC at 192.168.1.<n>. */
    private TestPc pc(int n, String cert) throws Exception { TestPc p = new TestPc(cert); pcs.add(p); network.put(ip(n), p); return p; }
    private void off(int n) throws IOException { network.remove(ip(n)).close(); }
    private static InetAddress ip(int n) throws IOException { return InetAddress.getByName("192.168.1." + n); }
    /** A socket on that network. */
    private Socket socket() {
        return new Socket() {
            private InetAddress at;
            @Override public void connect(SocketAddress to, int ms) throws IOException {
                at = ((InetSocketAddress) to).getAddress();
                TestPc p = network.get(at);
                if (p == null || ((InetSocketAddress) to).getPort() != 443) throw new ConnectException("nobody at " + to);
                super.connect(new InetSocketAddress("127.0.0.1", p.port), ms);
            }
            @Override public InetAddress getInetAddress() { return at; }
        };
    }
    private ShopFinder finder(ShopFinder.Way... ways) throws Exception {
        return new ShopFinder(HOST, 443, TestPc.trust(), this::socket, new ShopFinder.Saved() {
            @Override public String read() { return saved.get(); }
            @Override public void write(String a) { saved.set(a); }
        }, Arrays.asList(ways), now::get);
    }
    private static final ShopFinder.Way OUTAGE = () -> { throw new java.net.UnknownHostException("no internet"); };
    private static ShopFinder.Way says(int... ns) { return () -> { List<InetAddress> l = new ArrayList<>(); for (int n : ns) l.add(ip(n)); return l; }; }
    private static boolean missing(ShopFinder f) { try { f.where(null); return false; } catch (ShopFinder.NotFound e) { return !e.stranger; } }
    private static boolean stranger(ShopFinder f) { try { f.where(null); return false; } catch (ShopFinder.NotFound e) { return e.stranger; } }

    /** The server counts a connection a moment after we made it. */
    private static void settle(TestPc p, int asked) throws Exception {
        for (int i = 0; i < 200 && p.asked.get() < asked; i++) Thread.sleep(10);
        assertEquals("connections made to the PC", asked, p.asked.get());
    }

    @Test public void aNormalDay() throws Exception {
        TestPc riva = pc(2, "riva");
        AtomicInteger looks = new AtomicInteger();
        ShopFinder f = finder(() -> { looks.incrementAndGet(); return Collections.singletonList(ip(2)); });
        assertEquals(ip(2), f.where(null));
        assertEquals("kept for the next start", "192.168.1.2", saved.get());
        for (int i = 0; i < 20; i++) f.connect().close();
        assertEquals("looked for once", 1, looks.get());
        now.addAndGet(ShopFinder.FRESH_MS);
        settle(riva, 21);   // the first proof and the 20 connections
        f.where(null);
        settle(riva, 22);   // after a minute the PC proves itself again
        assertEquals("without looking for it", 1, looks.get());
    }

    @Test public void theInternetIsDown() throws Exception {
        pc(2, "riva");
        saved.set("192.168.1.2");
        assertEquals("the address of yesterday, asked of nobody", ip(2), finder(OUTAGE).where(null));
        saved.set(null);
        assertEquals("a tablet with none: the name on the Wi-Fi", ip(2), finder(OUTAGE, says(2)).where(null));
    }

    @Test public void aSlowWayHoldsNothingBack() throws Exception {
        pc(2, "riva");
        long t = System.nanoTime();
        finder(() -> { Thread.sleep(20_000); return Collections.emptyList(); }, says(2)).where(null);
        assertTrue("the public record can take long to give up", System.nanoTime() - t < 3_000_000_000L);
    }

    @Test public void theRouterMovedThePc() throws Exception {
        pc(2, "riva");
        ShopFinder f = finder(OUTAGE, says(3));
        saved.set("192.168.1.2");
        f.where(null);
        off(2);
        pc(3, "riva");
        try (Socket s = f.connect()) { assertEquals("the same tap goes through", ip(3), s.getInetAddress()); }
        assertEquals("192.168.1.3", saved.get());
    }

    @Test public void theOldAddressBelongsToAnotherMachine() throws Exception {
        pc(2, "riva");
        ShopFinder f = finder(says(3));
        saved.set("192.168.1.2");
        f.where(null);
        off(2);
        pc(2, "adam");      // e.g. a printer, or the neighbour's PC
        pc(3, "riva");
        f.recheck();        // the network changed
        assertEquals(ip(3), f.where(null));
    }

    @Test public void whoCannotProveItIsRefused() throws Exception {
        for (String cert : new String[] {"adam", "faked", "ended"}) {
            TestPc p = pc(2, cert);
            saved.set("192.168.1.2");
            ShopFinder f = finder(says(2));
            assertTrue(cert, stranger(f));
            assertEquals(cert + ": it never got one letter", 0, p.proved.get());
            try (Socket s = f.connect()) { fail(cert + ": connected"); } catch (IOException e) { /* right */ }
            off(2);
        }
    }

    @Test public void aFakerAnswersFirst() throws Exception {
        pc(2, "faked");
        pc(3, "riva");
        assertEquals("the real PC is still found", ip(3), finder(says(2), () -> { Thread.sleep(300); return Collections.singletonList(ip(3)); }).where(null));
        saved.set(null);
        assertEquals("also in one answer that names both", ip(3), finder(says(2, 3)).where(null));
    }

    @Test public void thePcIsOffThenOn() throws Exception {
        saved.set("192.168.1.2");
        AtomicInteger looks = new AtomicInteger();
        ShopFinder f = finder(() -> { looks.incrementAndGet(); return Collections.singletonList(ip(2)); });
        assertTrue(missing(f));
        for (int i = 0; i < 10; i++) assertTrue(missing(f));
        assertEquals("the page's other requests are told at once", 1, looks.get());
        assertEquals("a PC that is only off is not forgotten", "192.168.1.2", saved.get());
        pc(2, "riva");
        now.addAndGet(ShopFinder.QUIET_MS);
        assertEquals(ip(2), f.where(null));
    }

    @Test public void manyRequestsOneLook() throws Exception {
        TestPc p = pc(2, "riva");
        AtomicInteger looks = new AtomicInteger(), good = new AtomicInteger();
        ShopFinder f = finder(() -> { looks.incrementAndGet(); Thread.sleep(200); return Collections.singletonList(ip(2)); });
        CountDownLatch done = new CountDownLatch(30);
        for (int i = 0; i < 30; i++) TestPc.daemon(() -> { try (Socket s = f.connect()) { good.incrementAndGet(); } catch (IOException e) { /* counted */ } done.countDown(); });
        done.await();
        assertEquals(30, good.get());
        assertEquals(1, looks.get());
        assertFalse(p.asked.get() > 31);
    }

    @Test public void aBrokenNoteIsNoAddress() throws Exception {
        pc(2, "riva");
        for (String s : new String[] {"", "x", "evil.com", "999.1.1.1", "192.168.1.2/evil", null, ":::::"}) {
            saved.set(s);
            assertEquals(String.valueOf(s), ip(2), finder(says(2)).where(null));
        }
        saved.set(null);
        assertTrue("a way that breaks is only a way that found nothing", missing(finder(() -> Collections.emptyList(), () -> { throw new IllegalStateException("not foreseen"); })));
    }
}
