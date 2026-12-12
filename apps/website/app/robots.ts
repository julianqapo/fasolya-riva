// apps/website/app/robots.ts — fasolya.com/robots.txt: every page may be read by search engines, and where the list of
// pages is (sitemap.ts). Built as a plain file with the site.
import type { MetadataRoute } from "next";
import { SITE } from "./site.ts";

export const dynamic = "force-static";

export default function robots(): MetadataRoute.Robots {
  return { rules: { userAgent: "*", allow: "/" }, sitemap: `${SITE}/sitemap.xml` };
}
