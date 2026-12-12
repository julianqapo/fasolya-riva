// apps/customer/services.container.ts — the one place the customer app picks its service implementations (CLAUDE.md
// section 5). The customer app always uses the cloud (never a shop's local server): reads straight from Supabase, writes
// through the customer cloud API. The project comes from the environment: development and preview builds get the
// development project only (DEVELOPMENT DATABASE RULE).
import type { CustomerServices, PlaceInfo, SearchListing } from "@fasolya/services/customer";
import { readPlace, readSearchListings, supabaseCustomerServices } from "@fasolya/services/supabase/customer";

function project() {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  if (!url || !key) throw new Error("No database set: put the development project's NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY in .env (the repo's top folder)");
  return { url, key };
}

export function createServices(): CustomerServices {
  const { url, key } = project();
  return supabaseCustomerServices(url, key, process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY);   // the push key is public; none = no push
}

/** One place, read on the server for a shared link's preview ([slug]/layout.tsx). */
export const readPlaceOnServer = (slug: string): Promise<PlaceInfo | null> => { const { url, key } = project(); return readPlace(url, key, slug); };

/** The places listed for search engines, read on the server for the sitemap (sitemap.ts). */
export const readSearchListingsOnServer = (): Promise<SearchListing[]> => { const { url, key } = project(); return readSearchListings(url, key); };
