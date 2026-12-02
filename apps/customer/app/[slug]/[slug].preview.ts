// apps/customer/app/[slug]/[slug].preview.ts — what a shared link to a place shows before anyone opens it (the card
// WhatsApp, Telegram or Instagram draws for go.fasolya.com/<slug>): the place's name, what it is and its city, and
// Fasolya's logo. Why: a card that only said "Fasolya" gave no reason to tap it (CLAUDE.md section 2, How each app is
// served: the server builds this page so a shared link names the place). The line is in Arabic, the app's default
// language, since a link reader never says whose phone the card will show on. A place has no logo of its own yet, so the
// picture is Fasolya's. A link to no place, or to a closed one, gets Fasolya's plain card.
import type { Metadata } from "next";
import type { PlaceInfo } from "@fasolya/services/customer";
import { word } from "../format.ts";

const PLAIN: Metadata = { title: "Fasolya" };
const LOGO = { url: "/icon-512.png", width: 512, height: 512, alt: "Fasolya" };

/** `words`: the app's Arabic words (app/i18n/ar.json), for what the place is ("kind_of.restaurant": "مطعم"). */
export function previewOf(p: PlaceInfo | null, words: Record<string, string>): Metadata {
  if (!p || p.isClosed) return PLAIN;
  const kind = words[`kind_of.${p.type}`];
  const description = [kind, p.city ? word(p.city, "ar") : null].filter(Boolean).join(" · ");
  return {
    title: p.name,
    description,
    openGraph: { title: p.name, description, siteName: "Fasolya", type: "website", locale: "ar_IQ", images: [LOGO] },
    twitter: { card: "summary", title: p.name, description, images: [LOGO.url] },
  };
}
