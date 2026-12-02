// apps/customer/app/[slug]/layout.tsx — runs on the customer app's server for every page of a place (its menu, its table,
// its join link): only names the place in the shared link's preview ([slug].preview.ts); the pages under it draw
// themselves in the browser as before. A failed or slow read (3 seconds at most) gives Fasolya's plain card, never an error.
import type { Metadata } from "next";
import type { ReactNode } from "react";
import type { PlaceInfo } from "@fasolya/services/customer";
import { readPlaceOnServer } from "../../services.container.ts";
import { previewOf } from "./[slug].preview.ts";
import ar from "../i18n/ar.json";

export async function generateMetadata({ params }: { params: Promise<{ slug: string }> }): Promise<Metadata> {
  const { slug } = await params;
  let place: PlaceInfo | null = null;
  try { place = await readPlaceOnServer(decodeURIComponent(slug).toLowerCase()); }
  catch (e) { console.error("link preview: the place could not be read", slug, e); }   // the plain card instead; the page itself still works
  return previewOf(place, ar);
}

export default function PlaceLinks({ children }: { children: ReactNode }) {
  return children;
}
