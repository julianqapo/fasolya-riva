// apps/customer/app/[slug]/layout.tsx — runs on the customer app's server for every page of a place (its menu, its table,
// its join link): names the place in the shared link's preview and tells search engines what it is ([slug].preview.ts);
// the pages under it draw themselves in the browser as before. The place is read once for both (React's cache). A failed
// or slow read (3 seconds at most) gives Fasolya's plain card, never an error.
import type { Metadata } from "next";
import { cache, type ReactNode } from "react";
import type { PlaceInfo } from "@fasolya/services/customer";
import { readPlaceOnServer } from "../../services.container.ts";
import { placeData, previewOf } from "./[slug].preview.ts";
import ar from "../i18n/ar.json";

type Params = { params: Promise<{ slug: string }> };

/** null: no place has this link; undefined: it could not be read now. */
const read = cache(async (slug: string): Promise<PlaceInfo | null | undefined> => {
  try { return await readPlaceOnServer(decodeURIComponent(slug).toLowerCase()); }
  catch (e) { console.error("link preview: the place could not be read", slug, e); return undefined; }   // the plain card instead; the page itself still works
});

export async function generateMetadata({ params }: Params): Promise<Metadata> {
  return previewOf(await read((await params).slug), ar);
}

export default async function PlaceLinks({ params, children }: Params & { children: ReactNode }) {
  const data = placeData(await read((await params).slug));
  return <>{data && <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: data }} />}{children}</>;
}
