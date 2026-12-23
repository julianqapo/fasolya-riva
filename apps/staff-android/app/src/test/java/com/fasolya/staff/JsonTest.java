// apps/staff-android/.../JsonTest.java — the shop PC's answers are read as they are, and garbage is refused, never guessed (Json).
package com.fasolya.staff;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertThrows;

import java.util.Arrays;
import java.util.Collections;
import org.junit.Test;

public class JsonTest {
    @Test public void readsWhatTheShopPcSends() {
        Object m = Json.read(" [null, \"b1\", \"realtime:alerts\", \"phx_reply\", {\"status\":\"ok\",\"response\":{\"list\":[1,-2.5e1,true,false,null],\"empty\":{},\"none\":[]}}] ");
        assertEquals("phx_reply", Json.at(m, 3));
        assertEquals(Arrays.asList(1.0, -25.0, true, false, null), Json.at(m, 4, "response", "list"));
        assertEquals(Collections.emptyMap(), Json.at(m, 4, "response", "empty"));
        assertEquals(Collections.emptyList(), Json.at(m, 4, "response", "none"));
        assertEquals("طلب \"x\"\n\u0041/", Json.read("\"طلب \\\"x\\\"\\n\\u0041\\/\""));
        assertNull(Json.at(m, 9));
        assertNull(Json.at(m, 4, "no", "such"));
        assertNull(Json.at("text", "key"));
    }

    @Test public void garbageIsRefused() {
        String deep = String.join("", Collections.nCopies(100_000, "["));
        for (String bad : new String[] {"", " ", "{", "[1,", "[1 2]", "{\"a\"}", "{\"a\":}", "{a:1}", "\"open", "\"\\x\"", "\"\\u12\"", "\"\\uzzzz\"", "tru", "nul", "1 2", "--1", ".", "<html>", "[1]]", deep}) {
            assertThrows(bad.length() > 40 ? "deep" : bad, IllegalArgumentException.class, () -> Json.read(bad));
        }
    }
}
