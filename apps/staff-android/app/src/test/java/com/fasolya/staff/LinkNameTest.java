// apps/staff-android/.../LinkNameTest.java — what a person may write on the app's first screen (LinkName.java).
package com.fasolya.staff;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;

import org.junit.Test;

public class LinkNameTest {
    @Test public void aNameOrAnAddressThatHoldsIt() {
        for (String s : new String[] {"riva", "  Riva ", "riva.local.fasolya.com", "https://riva.local.fasolya.com/", "HTTPS://Riva.Local.Fasolya.com:443/bill?id=4",
            "http://riva-fasolya.local", "riva-fasolya-2.local", "go.fasolya.com/riva", "https://go.fasolya.com/riva/table?x=1"}) {
            assertEquals(s, "riva", LinkName.of(s));
        }
        assertEquals("adam-grill", LinkName.of("adam-grill"));
        assertEquals("the longest", "a" + "b".repeat(39), LinkName.of("a" + "b".repeat(39)));
        assertEquals("riva.local.fasolya.com", LinkName.host("riva"));
    }

    @Test public void anythingElseIsNoShop() {
        for (String s : new String[] {null, "", "  ", "ab", "-riva", "riva-", "1riva", "ri va", "ريفا", "riva.com", "evil.com/riva", "riva.local.fasolya.com.evil.com",
            "go.fasolya.com", "go.fasolya.com/", "a.b.local.fasolya.com", "192.168.1.20", "javascript:alert(1)", "riva\nx", "a" + "b".repeat(40), "x".repeat(5000)}) {
            assertNull(String.valueOf(s), LinkName.of(s));
        }
    }
}
