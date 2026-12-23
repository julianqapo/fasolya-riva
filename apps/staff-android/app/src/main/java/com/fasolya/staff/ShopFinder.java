// apps/staff-android/.../ShopFinder.java — finds the shop PC on the shop's own network, also with no internet (owner, 2026-12-22).
//   - The PC's name (<slug>.local.fasolya.com) becomes an address through the internet's public record, so in an outage a browser
//     cannot find the PC, although it is on the same Wi-Fi. This app asks in several ways: the address that worked last, the
//     public record, and the name the PC announces on the Wi-Fi (MdnsName).
//   - None of them is believed: an address counts only when the machine there proves it is this shop's PC, with the certificate for
//     that name (check). Its private key never leaves the PC, so nobody else can. Why: on the shop's Wi-Fi anyone can answer in the PC's
//     place. Example: a customer fakes an outage and answers for Riva's PC; his machine has no certificate for riva, so it is
//     refused before one letter of a password is sent.
//   - The address is proved again after a minute, and at once when a connection fails or the network changes (recheck). Why: the
//     router may give the PC's old address to a printer.
// Plain Java, no Android in it, so it is tested on any computer with real encrypted connections (ShopFinderTest).
package com.fasolya.staff;

import java.io.IOException;
import java.net.InetAddress;
import java.net.InetSocketAddress;
import java.net.Socket;
import java.util.ArrayList;
import java.util.Collection;
import java.util.List;
import java.util.Set;
import java.util.concurrent.CompletionService;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.ExecutorCompletionService;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;
import java.util.function.LongSupplier;
import javax.net.ssl.SSLException;
import javax.net.ssl.SSLParameters;
import javax.net.ssl.SSLSocket;
import javax.net.ssl.SSLSocketFactory;

final class ShopFinder {
    /** One way of asking where the PC is. It may be slow, wrong or fail: nothing it says is believed unproved. */
    interface Way { Collection<InetAddress> look() throws Exception; }
    /** Where the last good address is kept, so the app finds the PC when it is opened during an outage. */
    interface Saved { String read(); void write(String address); }
    /** Makes a socket on the shop's network (ShopNetwork). */
    interface Sockets { Socket open() throws IOException; }

    /** The PC was not found. stranger: something answered at one of the addresses, but could not prove it is this shop's PC. */
    static final class NotFound extends IOException {
        private static final long serialVersionUID = 1L;
        final boolean stranger;
        NotFound(boolean stranger) {
            super(stranger ? "something else answered in the shop PC's place" : "the shop PC was not found");
            this.stranger = stranger;
        }
    }

    static final long FRESH_MS = 60_000;     // a proved address is used this long without asking again
    static final long QUIET_MS = 2_000;      // after "not found", the page's other requests are told the same at once
    static final int CONNECT_MS = 2_000, PROOF_MS = 4_000, LOOK_MS = 8_000;

    private static final ExecutorService THREADS = Executors.newCachedThreadPool(r -> {
        Thread t = new Thread(r, "shop-finder");
        t.setDaemon(true);
        return t;
    });

    private final String host;
    private final int port;
    private final SSLSocketFactory tls;
    private final Sockets sockets;
    private final Saved saved;
    private final List<Way> ways;
    private final LongSupplier clock;
    private InetAddress at;            // proved, at provedAt
    private long provedAt;
    private NotFound failure;          // the last look's, at failedAt
    private long failedAt;
    private volatile boolean stale;    // recheck() was called since

    ShopFinder(String host, int port, SSLSocketFactory tls, Sockets sockets, Saved saved, List<Way> ways, LongSupplier clock) {
        this.host = host; this.port = port; this.tls = tls; this.sockets = sockets; this.saved = saved; this.ways = ways; this.clock = clock;
    }

    /** A connection to the shop PC, not encrypted yet: whoever asked for it does that, up to the PC itself (ShopProxy). */
    Socket connect() throws IOException {
        InetAddress a = where(null);
        try { return reach(a); } catch (IOException e) { return reach(where(a)); }
    }

    /** The PC's proved address. dead: the address that just failed; it is not used again unproved. */
    synchronized InetAddress where(InetAddress dead) throws NotFound {
        long now = clock.getAsLong();
        boolean again = stale;
        stale = false;
        if (at != null && !again && !at.equals(dead) && now - provedAt < FRESH_MS) return at;
        if (at == null && !again && failure != null && now - failedAt < QUIET_MS) throw failure;
        InetAddress last = at != null ? at : last();
        AtomicBoolean stranger = new AtomicBoolean();
        Set<InetAddress> tried = ConcurrentHashMap.newKeySet();
        InetAddress found = last != null && proved(last, tried, stranger) ? last : look(tried, stranger);
        if (found == null) {
            at = null;
            failure = new NotFound(stranger.get());
            failedAt = clock.getAsLong();
            throw failure;
        }
        if (!found.equals(last)) saved.write(found.getHostAddress());
        at = found;
        provedAt = clock.getAsLong();
        failure = null;
        return found;
    }

    /** The network changed, or a page was refused: the address is proved again before it is used. It never waits for a look that
     *  is going on: the window calls it, and a window that waits looks frozen. */
    void recheck() { stale = true; }

    /** Every way at the same time; the first address that proves itself wins. Why together: with no internet the public record
     *  answers only after many seconds, while the PC on the Wi-Fi answers in a moment. */
    private InetAddress look(Set<InetAddress> tried, AtomicBoolean stranger) {
        CompletionService<InetAddress> asked = new ExecutorCompletionService<>(THREADS);
        List<Future<InetAddress>> all = new ArrayList<>();
        for (Way way : ways) all.add(asked.submit(() -> {
            for (InetAddress a : way.look()) if (proved(a, tried, stranger)) return a;
            return null;
        }));
        long end = System.nanoTime() + TimeUnit.MILLISECONDS.toNanos(LOOK_MS);
        try {
            for (int i = 0; i < all.size(); i++) {
                Future<InetAddress> f = asked.poll(end - System.nanoTime(), TimeUnit.NANOSECONDS);
                if (f == null) return null;
                try { InetAddress a = f.get(); if (a != null) return a; } catch (java.util.concurrent.ExecutionException e) { /* this way failed: the others answer */ }
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } finally {
            for (Future<InetAddress> f : all) f.cancel(true);
        }
        return null;
    }

    /** True when the machine at this address holds the certificate for the shop's name (checked like a browser: who signed it,
     *  its dates, its name). Each address is asked once per look. */
    private boolean proved(InetAddress a, Set<InetAddress> tried, AtomicBoolean stranger) {
        if (!tried.add(a)) return false;
        try (Socket plain = reach(a)) {
            plain.setSoTimeout(PROOF_MS);
            try (SSLSocket s = (SSLSocket) tls.createSocket(plain, host, port, true)) {
                SSLParameters p = s.getSSLParameters();
                p.setEndpointIdentificationAlgorithm("HTTPS");   // the name on the certificate must be this shop's
                s.setSSLParameters(p);
                s.startHandshake();
                return true;
            } catch (SSLException e) {
                stranger.set(true);
                return false;
            }
        } catch (IOException | RuntimeException e) {
            return false;   // nobody there, or not answering
        }
    }

    private Socket reach(InetAddress a) throws IOException {
        Socket s = sockets.open();
        try {
            s.connect(new InetSocketAddress(a, port), CONNECT_MS);
            s.setTcpNoDelay(true);
            return s;
        } catch (IOException | RuntimeException e) {
            s.close();
            throw e;
        }
    }

    private InetAddress last() {
        String a = saved.read();
        // only a number is read: a name would be asked of the internet here
        if (a == null || !a.matches("[0-9.]{7,15}|[0-9a-fA-F:%.a-z]*:[0-9a-fA-F:%.a-z]*")) return null;
        try { return InetAddress.getByName(a); } catch (IOException e) { return null; }
    }
}
