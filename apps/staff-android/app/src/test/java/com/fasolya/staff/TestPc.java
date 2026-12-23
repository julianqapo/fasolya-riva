// apps/staff-android/.../TestPc.java — a stand-in for the shop PC's encrypted door, on this computer (127.0.0.1): a real TLS server
// with a certificate for a name, signed by an authority made for the tests. Used by ShopFinderTest and ShopProxyTest. The certificates are
// made with the JDK's own keytool in a temporary folder, so nothing secret is in the repo and nothing ever runs out.
package com.fasolya.staff;

import java.io.Closeable;
import java.io.File;
import java.io.FileInputStream;
import java.io.InputStream;
import java.net.InetAddress;
import java.net.Socket;
import java.nio.file.Files;
import java.nio.file.Path;
import java.security.KeyStore;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.Collections;
import java.util.List;
import java.util.concurrent.atomic.AtomicInteger;
import javax.net.ssl.KeyManagerFactory;
import javax.net.ssl.SSLContext;
import javax.net.ssl.SSLServerSocket;
import javax.net.ssl.SSLSocketFactory;
import javax.net.ssl.TrustManagerFactory;

final class TestPc implements Closeable {
    private static final char[] PASS = "test-only".toCharArray();
    private static Path folder;
    final AtomicInteger asked = new AtomicInteger();     // connections made to it
    final AtomicInteger proved = new AtomicInteger();    // the ones that finished the encrypted greeting
    final int port;
    private final SSLServerSocket door;
    private final List<Socket> open = Collections.synchronizedList(new ArrayList<>());

    /** cert: a file name given to certificate(). It answers every line with "pc:" and the line. */
    TestPc(String cert) throws Exception {
        door = door(cert);
        this.port = door.getLocalPort();
        daemon(() -> {
            while (!door.isClosed()) {
                try { Socket s = door.accept(); asked.incrementAndGet(); open.add(s); daemon(() -> talk(s)); } catch (Exception e) { return; }
            }
        });
    }

    /** An encrypted door on this computer with that certificate (TestShop's too). */
    static SSLServerSocket door(String cert) throws Exception {
        KeyManagerFactory keys = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm());
        keys.init(store(cert), PASS);
        SSLContext c = SSLContext.getInstance("TLS");
        c.init(keys.getKeyManagers(), null, null);
        return (SSLServerSocket) c.getServerSocketFactory().createServerSocket(0, 50, InetAddress.getByName("127.0.0.1"));
    }

    private void talk(Socket s) {
        try (Socket it = s) {
            InputStream in = it.getInputStream();
            StringBuilder line = new StringBuilder();
            for (int c; (c = in.read()) >= 0; ) {
                if (c != '\n') { line.append((char) c); continue; }
                proved.incrementAndGet();
                it.getOutputStream().write(("pc:" + line + "\n").getBytes("ISO-8859-1"));
                line.setLength(0);
            }
        } catch (Exception e) { /* the other side left */ }
    }

    @Override public void close() {
        try { door.close(); } catch (Exception e) { /* closed */ }
        synchronized (open) { for (Socket s : open) try { s.close(); } catch (Exception e) { /* closed */ } }
    }

    static void daemon(Runnable r) { Thread t = new Thread(r); t.setDaemon(true); t.start(); }

    /** The app's side: trusts only the tests' authority, as the tablet trusts the public ones. */
    static SSLSocketFactory trust() throws Exception {
        TrustManagerFactory t = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm());
        KeyStore only = KeyStore.getInstance("PKCS12");
        only.load(null, null);
        only.setCertificateEntry("ca", store("ca").getCertificate("ca"));
        t.init(only);
        SSLContext c = SSLContext.getInstance("TLS");
        c.init(null, t.getTrustManagers(), null);
        return c.getSocketFactory();
    }

    /** Makes a certificate `file` for `name`. signedBy: "ca", or null for one that signed itself. start: keytool's -startdate. */
    static synchronized void certificate(String file, String name, String signedBy, String start, int days) throws Exception {
        if (folder == null) {
            folder = Files.createTempDirectory("fasolya-android-test");
            keytool("-genkeypair", "-alias", "ca", "-keystore", path("ca"), "-dname", "CN=Test authority", "-ext", "bc:c", "-validity", "3650");
        }
        if (Files.exists(folder.resolve(file + ".p12"))) return;
        keytool("-genkeypair", "-alias", file, "-keystore", path(file), "-dname", "CN=" + name, "-ext", "san=dns:" + name, "-startdate", start, "-validity", "" + days);
        if (signedBy == null) return;
        String csr = folder.resolve(file + ".csr").toString(), crt = folder.resolve(file + ".crt").toString(), ca = folder.resolve("ca.crt").toString();
        keytool("-certreq", "-alias", file, "-keystore", path(file), "-file", csr);
        keytool("-gencert", "-alias", signedBy, "-keystore", path(signedBy), "-infile", csr, "-outfile", crt, "-ext", "san=dns:" + name, "-startdate", start, "-validity", "" + days);
        keytool("-exportcert", "-alias", "ca", "-keystore", path("ca"), "-file", ca);
        keytool("-importcert", "-noprompt", "-alias", "ca", "-keystore", path(file), "-file", ca);
        keytool("-importcert", "-noprompt", "-alias", file, "-keystore", path(file), "-file", crt);
    }

    private static String path(String file) { return folder.resolve(file + ".p12").toString(); }

    private static KeyStore store(String file) throws Exception {
        KeyStore k = KeyStore.getInstance("PKCS12");
        try (InputStream in = new FileInputStream(path(file))) { k.load(in, PASS); }
        return k;
    }

    private static void keytool(String... args) throws Exception {
        List<String> all = new ArrayList<>(Arrays.asList(System.getProperty("java.home") + File.separator + "bin" + File.separator + "keytool"));
        all.addAll(Arrays.asList(args));
        all.addAll(Arrays.asList("-storepass", new String(PASS), "-storetype", "PKCS12"));
        if (args[0].equals("-genkeypair")) all.addAll(Arrays.asList("-keyalg", "RSA", "-keysize", "2048"));
        Process p = new ProcessBuilder(all).redirectErrorStream(true).start();
        String said = new String(p.getInputStream().readAllBytes());
        if (p.waitFor() != 0) throw new IllegalStateException("keytool " + args[0] + ": " + said);
    }
}
