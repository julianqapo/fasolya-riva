// apps/staff-android/.../ShopProxyTest.java — the app's own door to the shop PC (ShopProxy.java): it carries an encrypted connection
// whole, leads nowhere else, and garbage at it never stops it (CLAUDE.md section 9, NOTHING STOPS THE PROGRAM).
package com.fasolya.staff;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;
import static org.junit.Assert.fail;

import java.io.ByteArrayOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.NetworkInterface;
import java.net.Socket;
import java.net.SocketException;
import java.util.Collections;
import java.util.Random;
import java.util.concurrent.CountDownLatch;
import java.util.concurrent.atomic.AtomicInteger;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.SSLSocket;
import org.junit.After;
import org.junit.Before;
import org.junit.BeforeClass;
import org.junit.Test;

public class ShopProxyTest {
    private static final String HOST = "riva.local.fasolya.com";
    private TestPc pc;
    private ShopProxy door;

    @BeforeClass public static void certificates() throws Exception { TestPc.certificate("riva", HOST, "ca", "-1d", 90); }
    @Before public void on() throws Exception {
        pc = new TestPc("riva");
        door = new ShopProxy(HOST, 443, () -> new Socket("127.0.0.1", pc.port));
    }
    @After public void off() { door.close(); pc.close(); }

    private Socket knock() throws IOException { Socket s = new Socket("127.0.0.1", door.port()); s.setSoTimeout(5_000); return s; }
    private static String head(InputStream in) throws IOException {
        ByteArrayOutputStream b = new ByteArrayOutputStream();
        while (!b.toString("ISO-8859-1").endsWith("\r\n\r\n")) { int c = in.read(); if (c < 0) break; b.write(c); }
        return b.toString("ISO-8859-1");
    }
    private String ask(String request) throws IOException {
        try (Socket s = knock()) { s.getOutputStream().write(request.getBytes("ISO-8859-1")); return head(s.getInputStream()); }
    }
    /** What the page does: CONNECT, then its own encryption up to the PC, its certificate checked for the shop's name. */
    private SSLSocket page() throws Exception {
        Socket s = knock();
        s.getOutputStream().write(("CONNECT " + HOST + ":443 HTTP/1.1\r\nHost: " + HOST + ":443\r\nUser-Agent: x\r\n\r\n").getBytes("ISO-8859-1"));
        assertEquals("HTTP/1.1 200 Connection Established\r\n\r\n", head(s.getInputStream()));
        SSLSocket tls = (SSLSocket) TestPc.trust().createSocket(s, HOST, 443, true);
        SSLParameters p = tls.getSSLParameters();
        p.setEndpointIdentificationAlgorithm("HTTPS");
        tls.setSSLParameters(p);
        return tls;
    }
    private static String say(SSLSocket s, String line) throws IOException {
        s.getOutputStream().write((line + "\n").getBytes("ISO-8859-1"));
        StringBuilder b = new StringBuilder();
        for (int c; (c = s.getInputStream().read()) >= 0 && c != '\n'; ) b.append((char) c);
        return b.toString();
    }

    @Test public void thePageReachesThePcEncrypted() throws Exception {
        try (SSLSocket s = page()) {
            assertEquals("pc:hello", say(s, "hello"));
            Thread.sleep(300);
            assertEquals("a live connection stays", "pc:again", say(s, "again"));
            String big = "x".repeat(400_000);
            assertEquals("pc:" + big, say(s, big));
        }
    }

    @Test public void manyAtOnce() throws Exception {
        CountDownLatch done = new CountDownLatch(40);
        AtomicInteger good = new AtomicInteger();
        for (int i = 0; i < 40; i++) {
            int n = i;
            TestPc.daemon(() -> { try (SSLSocket s = page()) { if (say(s, "t" + n).equals("pc:t" + n)) good.incrementAndGet(); } catch (Exception e) { /* counted */ } done.countDown(); });
        }
        done.await();
        assertEquals(40, good.get());
    }

    @Test public void itLeadsToTheShopPcOnly() throws Exception {
        for (String to : new String[] {"evil.com:443", HOST + ":80", HOST + ":22", "127.0.0.1:443", "adam.local.fasolya.com:443", HOST + ".evil.com:443", HOST, ""}) {
            assertTrue(to, ask("CONNECT " + to + " HTTP/1.1\r\n\r\n").matches("HTTP/1.1 40[35] [\\s\\S]*"));
        }
        assertTrue(ask("GET http://" + HOST + "/ HTTP/1.1\r\n\r\n").startsWith("HTTP/1.1 405"));
        assertEquals("the PC never heard of any of them", 0, pc.asked.get());
    }

    @Test public void itListensOnThisDeviceOnly() throws Exception {
        for (NetworkInterface card : Collections.list(NetworkInterface.getNetworkInterfaces())) {
            for (InetAddress a : Collections.list(card.getInetAddresses())) {
                if (a.isLoopbackAddress()) continue;
                try (Socket s = new Socket()) {      // this computer's own address on its network, as another device would knock
                    s.connect(new InetSocketAddress(a, door.port()), 1_000);
                    fail("the door answers at " + a);
                } catch (IOException e) { /* right: nobody there */ }
            }
        }
    }

    @Test public void thePcCannotBeReached() throws Exception {
        try (ShopProxy off = new ShopProxy(HOST, 443, () -> { throw new ShopFinder.NotFound(false); }); Socket s = new Socket("127.0.0.1", off.port())) {
            s.getOutputStream().write(("CONNECT " + HOST + ":443 HTTP/1.1\r\n\r\n").getBytes("ISO-8859-1"));
            assertTrue(head(s.getInputStream()).startsWith("HTTP/1.1 502"));
        }
        try (ShopProxy odd = new ShopProxy(HOST, 443, () -> { throw new IllegalStateException("not foreseen"); }); Socket s = new Socket("127.0.0.1", odd.port())) {
            s.getOutputStream().write(("CONNECT " + HOST + ":443 HTTP/1.1\r\n\r\n").getBytes("ISO-8859-1"));
            assertTrue(head(s.getInputStream()).startsWith("HTTP/1.1 502"));
        }
    }

    @Test public void garbageNeverStopsIt() throws Exception {
        Random r = new Random(7);
        for (int i = 0; i < 200; i++) {
            try (Socket s = knock()) {
                byte[] b = new byte[r.nextInt(12_000)];
                r.nextBytes(b);
                OutputStream out = s.getOutputStream();
                if (i % 3 == 0) out.write("CONNECT ".getBytes("ISO-8859-1"));
                out.write(b);
                if (i % 2 == 0) s.shutdownOutput();
            } catch (SocketException e) { /* it hung up on us: right */ }
        }
        for (int i = 0; i < 50; i++) knock().close();   // came and went without a word
        try (SSLSocket s = page()) { assertEquals("pc:still here", say(s, "still here")); }
    }

    @Test public void onePageLeavingFreesBothSides() throws Exception {
        for (int i = 0; i < 300; i++) try (SSLSocket s = page()) { say(s, "x"); }   // more than MAX_OPEN in all: each one was let go
        SSLSocket s = page();
        say(s, "x");
        pc.close();                                                                // the PC goes off in the middle
        int c;
        try { c = s.getInputStream().read(); } catch (IOException e) { c = -1; }
        assertEquals("the page is told, it does not wait for good", -1, c);
    }

    @Test public void closedWithTheShop() throws Exception {
        SSLSocket s = page();
        say(s, "x");
        door.close();
        int c;
        try { c = s.getInputStream().read(); } catch (IOException e) { c = -1; }
        assertEquals(-1, c);
    }
}
