// apps/staff-android/.../Json.java — reads the shop PC's answers for the alerts (LiveLine, OrderWatch): an object as a Map, a list as a List, text as a
// String, a number as a Double. Why not Android's own reader: the parts that read it are tested on any computer, where Android's is not there.
// Anything that is not JSON, or is nested past DEEP, is refused (IllegalArgumentException), never guessed: a broken message ends nothing
// but itself. Plain Java, no Android in it (JsonTest).
package com.fasolya.staff;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

final class Json {
    private static final int DEEP = 32;
    private final String s;
    private int i;

    private Json(String s) { this.s = s; }

    static Object read(String text) {
        Json j = new Json(text);
        Object v = j.value(0);
        j.space();
        if (j.i != text.length()) throw j.wrong();
        return v;
    }

    /** The value under these keys (a name in an object, a number in a list); null where one is missing. */
    static Object at(Object v, Object... path) {
        for (Object p : path) {
            if (v instanceof Map && p instanceof String) v = ((Map<?, ?>) v).get(p);
            else if (v instanceof List && p instanceof Integer && (Integer) p < ((List<?>) v).size()) v = ((List<?>) v).get((Integer) p);
            else return null;
        }
        return v;
    }
    static List<?> list(Object v) { return v instanceof List ? (List<?>) v : new ArrayList<>(); }

    private Object value(int deep) {
        if (deep > DEEP) throw wrong();
        space();
        switch (next()) {
            case '{': {
                Map<String, Object> m = new LinkedHashMap<>();
                space();
                if (peek() == '}') { i++; return m; }
                do {
                    space();
                    if (next() != '"') throw wrong();
                    String key = text();
                    space();
                    if (next() != ':') throw wrong();
                    m.put(key, value(deep + 1));
                    space();
                } while (more('}'));
                return m;
            }
            case '[': {
                List<Object> l = new ArrayList<>();
                space();
                if (peek() == ']') { i++; return l; }
                do { l.add(value(deep + 1)); space(); } while (more(']'));
                return l;
            }
            case '"': return text();
            case 't': return word("true", Boolean.TRUE);
            case 'f': return word("false", Boolean.FALSE);
            case 'n': return word("null", null);
            default: {
                int from = --i;
                while (i < s.length() && "+-.0123456789eE".indexOf(s.charAt(i)) >= 0) i++;
                try { return Double.valueOf(s.substring(from, i)); } catch (NumberFormatException e) { throw wrong(); }
            }
        }
    }

    private boolean more(char end) {
        char c = next();
        if (c == ',') return true;
        if (c == end) return false;
        throw wrong();
    }

    private Object word(String w, Object v) {
        if (!s.startsWith(w, i - 1)) throw wrong();
        i += w.length() - 1;
        return v;
    }

    private String text() {
        StringBuilder b = new StringBuilder();
        for (char c; (c = next()) != '"'; ) {
            if (c != '\\') { b.append(c); continue; }
            c = next();
            int at = "\"\\/bfnrt".indexOf(c);
            if (at >= 0) b.append("\"\\/\b\f\n\r\t".charAt(at));
            else if (c == 'u' && i + 4 <= s.length()) {
                try { b.append((char) Integer.parseInt(s.substring(i, i + 4), 16)); } catch (NumberFormatException e) { throw wrong(); }
                i += 4;
            } else throw wrong();
        }
        return b.toString();
    }

    private void space() { while (i < s.length() && " \t\r\n".indexOf(s.charAt(i)) >= 0) i++; }
    private char peek() { if (i >= s.length()) throw wrong(); return s.charAt(i); }
    private char next() { char c = peek(); i++; return c; }
    private IllegalArgumentException wrong() { return new IllegalArgumentException("not JSON at " + i); }
}
