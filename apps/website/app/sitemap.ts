// apps/website/app/sitemap.ts — fasolya.com/sitemap.xml: the site's pages for search engines, each language's address with
// its three other versions beside it (site.ts). /restaurant/ is left out: it names fasolya.com as its own (canonical).
import type { MetadataRoute } from "next";
import { pathFor, SITE, SITE_LANGUAGES } from "./site.ts";

export const dynamic = "force-static";

export default function sitemap(): MetadataRoute.Sitemap {
  const languages = Object.fromEntries(SITE_LANGUAGES.map((l) => [l, SITE + pathFor(l)]));
  return SITE_LANGUAGES.map((l) => ({ url: SITE + pathFor(l), changeFrequency: "monthly", priority: l === "ar" ? 1 : 0.9, alternates: { languages } }));
}
