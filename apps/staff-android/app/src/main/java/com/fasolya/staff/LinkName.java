// apps/staff-android/.../LinkName.java — which shop this device is for: its link name (business.organization_slug, sql/RULES.md:
// SLUG RULE), written by a person on the app's first screen. People paste what they have, so an address that holds the name is
// understood too: "Riva", "riva.local.fasolya.com", "https://go.fasolya.com/riva", "http://riva-fasolya.local/".
// Plain Java, no Android in it, so it is tested on any computer (LinkNameTest).
package com.fasolya.staff;

import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

final class LinkName {
    private LinkName() { }

    /** The database's own rule for a link name (business_organization_slug_check). */
    private static final Pattern NAME = Pattern.compile("[a-z][a-z0-9-]{1,38}[a-z0-9]");
    private static final Pattern SHOP = Pattern.compile("([a-z0-9-]+)\\.local\\.fasolya\\.com");
    private static final Pattern ANNOUNCED = Pattern.compile("([a-z0-9-]+)-fasolya(?:-\\d)?\\.local");

    /** The link name in what was typed; null when there is none (then nothing is looked for). */
    static String of(String typed) {
        if (typed == null || typed.length() > 300) return null;
        String s = typed.trim().toLowerCase(Locale.ROOT).replaceFirst("^https?://", "");
        int slash = s.indexOf('/');
        String host = (slash < 0 ? s : s.substring(0, slash)).replaceFirst(":\\d+$", "");
        String name = host;
        Matcher shop = SHOP.matcher(host), announced = ANNOUNCED.matcher(host);
        if (shop.matches()) name = shop.group(1);
        else if (announced.matches()) name = announced.group(1);
        else if (host.equals("go.fasolya.com") && slash >= 0) name = s.substring(slash + 1).split("[/?#]", 2)[0];
        return NAME.matcher(name).matches() ? name : null;
    }

    /** The shop PC's own address: the name on its certificate (CLAUDE.md section 2, Local address and HTTPS). */
    static String host(String name) { return name + ".local.fasolya.com"; }
}
