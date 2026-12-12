// apps/customer/app/sitemap.ts — go.fasolya.com/sitemap.xml: the places whose owners let search engines show them (SEARCH
// LISTING RULE, Settings → Business on the staff app), read as a visitor (list_search_listings). Never every place: the list
// of businesses is for signed-in customers (sql/RULES.md, BUSINESS DIRECTORY RULE). Built again at most every hour.
// A read that fails answers an error (500), never an empty list, so search engines keep the last sitemap they read.
import type { MetadataRoute } from "next";
import { readSearchListingsOnServer } from "../services.container.ts";

export const revalidate = 3600;

export default async function sitemap(): Promise<MetadataRoute.Sitemap> {
  const places = await readSearchListingsOnServer();
  return places.map((p) => ({ url: `https://go.fasolya.com/${p.slug}`, lastModified: p.updatedAt }));
}
