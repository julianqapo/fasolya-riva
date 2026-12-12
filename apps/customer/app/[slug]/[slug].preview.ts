// apps/customer/app/[slug]/[slug].preview.ts — what a shared link to a place shows before anyone opens it (the card
// WhatsApp, Telegram or Instagram draws for go.fasolya.com/<slug>): the place's name, what it is and its city, and
// Fasolya's logo. Why: a card that only said "Fasolya" gave no reason to tap it (CLAUDE.md section 2, How each app is
// served: the server builds this page so a shared link names the place). The line is in Arabic, the app's default
// language, since a link reader never says whose phone the card will show on. A place has no logo of its own yet, so the
// picture is Fasolya's. A link to no place, or to a closed one, gets Fasolya's plain card, marked for search engines to
// leave out (noindex). A place's page names its own lower-case address as the one to show (canonical), and placeData
// tells Google what it is (a restaurant, in Erbil), so "Riva Erbil" in a search finds it.
import type { Metadata } from "next";
import type { PlaceInfo } from "@fasolya/services/customer";
import { word } from "../format.ts";
import { typeOf } from "../../business-types/index.ts";

const PLAIN: Metadata = { title: "Fasolya" };
/** The customer app's one address (app/layout.tsx: metadataBase). */
const APP = "https://go.fasolya.com";
const LOGO = { url: "/icon-512.png", width: 512, height: 512, alt: "Fasolya" };

/** `words`: the app's Arabic words (app/i18n/ar.json), for what the place is ("kind_of.restaurant": "مطعم"). */
/** `p`: undefined when the place could not be read (slow or failed): the plain card, but never "leave out", so a slow
 *  moment while Google reads the page never takes a real place out of its results. */
export function previewOf(p: PlaceInfo | null | undefined, words: Record<string, string>): Metadata {
  if (p === undefined) return PLAIN;
  if (!p || p.isClosed) return { ...PLAIN, robots: { index: false } };
  const kind = words[`kind_of.${p.type}`];
  const description = [kind, p.city ? word(p.city, "ar") : null].filter(Boolean).join(" · ");
  return {
    title: p.name,
    description,
    alternates: { canonical: `/${p.slug}` },
    openGraph: { title: p.name, description, siteName: "Fasolya", type: "website", locale: "ar_IQ", images: [LOGO] },
    twitter: { card: "summary", title: p.name, description, images: [LOGO.url] },
    // its owner did not list it (SEARCH LISTING RULE): its card still shows on WhatsApp, but search engines leave it out
    ...(p.inSearch ? {} : { robots: { index: false } }),
  };
}

/** The place in schema.org's words, as text for a <script type="application/ld+json"> on its page; null for no place or a
 *  closed one. "<" is escaped so no name can close the script. */
export function placeData(p: PlaceInfo | null | undefined): string | null {
  if (!p || p.isClosed) return null;
  const url = `${APP}/${p.slug}`;
  const schema = typeOf(p.type)?.schema;   // what the type's file says it is; a type the app does not show yet: a plain local business
  const data = {
    "@context": "https://schema.org",
    "@type": schema?.type ?? "LocalBusiness",
    name: p.name,
    url,
    ...(p.city ? { address: { "@type": "PostalAddress", addressLocality: p.city.en || p.city.ar } } : {}),
    ...(schema?.menu ? { hasMenu: url } : {}),
  };
  return JSON.stringify(data).replace(/</g, "\\u003c");
}
