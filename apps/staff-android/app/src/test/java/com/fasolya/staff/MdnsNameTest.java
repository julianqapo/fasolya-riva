// apps/staff-android/.../MdnsNameTest.java — the question the app asks the Wi-Fi for the shop PC, and reading what comes back
// (MdnsName.java): anyone on the Wi-Fi can send anything there. The answer below is what the shop PC's own library sent
// (multicast-dns 7, shop-pc/server); scripts/android-app.test.ts reads our question with that same library.
package com.fasolya.staff;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import java.net.InetAddress;
import java.util.Arrays;
import java.util.Collection;
import java.util.List;
import java.util.Random;
import org.junit.Test;

public class MdnsNameTest {
    private static final List<String> RIVA = MdnsName.names("riva");
    private static byte[] hex(String s) { String h = s.replace(" ", ""); byte[] b = new byte[h.length() / 2]; for (int i = 0; i < b.length; i++) b[i] = (byte) Integer.parseInt(h.substring(2 * i, 2 * i + 2), 16); return b; }
    static String hex(byte[] b) { StringBuilder s = new StringBuilder(); for (byte x : b) s.append(String.format("%02x", x)); return s.toString(); }
    private static Collection<InetAddress> read(byte[] b) { return MdnsName.answers(b, b.length, RIVA); }

    /** riva-fasolya.local A 192.168.1.20, ttl 120 */
    private static final String ANSWER = "0000 8400 0000 0001 0000 0000 0c 726976612d6661736f6c7961 05 6c6f63616c 00 0001 0001 00000078 0004 c0a80114";

    @Test public void theNamesAPcMayHave() {
        assertEquals("riva-fasolya.local", RIVA.get(0));
        assertEquals("riva-fasolya-9.local", RIVA.get(8));
        assertEquals(9, RIVA.size());
    }

    @Test public void theQuestion() {
        assertEquals("0000 0000 0001 0000 0000 0000 0c 726976612d6661736f6c7961 05 6c6f63616c 00 0001 0001".replace(" ", ""),
            hex(MdnsName.question(RIVA.subList(0, 1))));
        assertTrue("fits one message", MdnsName.question(RIVA).length < 1_400);
    }

    @Test public void theAnswer() throws Exception {
        List<InetAddress> pc = Arrays.asList(InetAddress.getByName("192.168.1.20"));
        assertEquals(pc, new java.util.ArrayList<>(read(hex(ANSWER))));
        assertEquals("with the 'replace what you knew' bit", pc, new java.util.ArrayList<>(read(hex(ANSWER.replace("0001 0001 0000", "0001 8001 0000")))));
        assertEquals("capitals", pc, new java.util.ArrayList<>(read(hex(ANSWER.replace("72697661", "52495641")))));
        assertEquals("the question repeated, the name pointing back at it", pc, new java.util.ArrayList<>(read(hex(
            "0000 8400 0001 0001 0000 0000 0c 726976612d6661736f6c7961 05 6c6f63616c 00 0001 0001 c00c 0001 0001 00000078 0004 c0a80114"))));
    }

    @Test public void whatIsNotForUs() {
        assertTrue("another shop's PC", read(hex(ANSWER.replace("72697661", "6164616d"))).isEmpty());
        assertTrue("a question, not an answer", read(hex(ANSWER.replace("8400", "0000"))).isEmpty());
        assertTrue("not an address record", read(hex(ANSWER.replace("0001 0001 0000", "0010 0001 0000"))).isEmpty());
        assertTrue("an address of a wrong length", read(hex(ANSWER.replace("0004 c0a80114", "0002 c0a8"))).isEmpty());
    }

    @Test(timeout = 20_000) public void brokenMessages() {
        byte[] good = hex(ANSWER);
        for (int n = 0; n < good.length; n++) assertTrue("cut at " + n, MdnsName.answers(good, n, RIVA).isEmpty());
        assertTrue("a name in a circle", read(hex("0000 8400 0000 0001 0000 0000 c00c 0001 0001 00000078 0004 c0a80114")).isEmpty());
        assertTrue("65,535 records promised, none there", read(hex("0000 8400 ffff ffff ffff ffff")).isEmpty());
        Random r = new Random(11);
        for (int i = 0; i < 200_000; i++) {
            byte[] b = i % 2 == 0 ? good.clone() : new byte[r.nextInt(120)];
            if (i % 2 == 0) for (int k = 0; k < 3; k++) b[r.nextInt(b.length)] = (byte) r.nextInt(256); else r.nextBytes(b);
            MdnsName.answers(b, b.length + r.nextInt(3), RIVA);   // never throws, never reads past the end
        }
    }
}
