// apps/customer/app/robots.ts — go.fasolya.com/robots.txt: search engines may read a place's own page
// (go.fasolya.com/<slug>, its name and menu, open to anyone: sql/RULES.md, LOOK BEFORE SIGNING IN), never a customer's own
// pages (login, orders, account) nor a table's join link, which carries the table's secret. Why: "Riva menu" in Google
// should open Riva's page; a join link found in Google would seat a stranger at someone's table. The sitemap names only the
// places whose owners listed them (sitemap.ts, SEARCH LISTING RULE).
import type { MetadataRoute } from "next";

export default function robots(): MetadataRoute.Robots {
  return { rules: { userAgent: "*", allow: "/", disallow: ["/login", "/account", "/orders", "/*/join/", "/*/table"] },
    sitemap: "https://go.fasolya.com/sitemap.xml" };
}
