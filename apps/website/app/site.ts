// apps/website/app/site.ts — what search engines and shared links read about fasolya.com, in each of the four languages:
// each language's own address (Arabic at fasolya.com/, the others at /en/, /syr/, /ku/), the title and line Google shows,
// the links between the four versions (hreflang), and what Fasolya is in schema.org's words (the price, the features).
// Why an address per language: Google reads a page once, in the words its HTML holds; when the language only switched in
// the browser, only the Arabic page could ever be found, and a search in English found nothing (owner, 2026-12-12).
import type { Metadata, Viewport } from "next";
import { LANGUAGES, type Language } from "@fasolya/ui/i18n";
import { FEATURES, MONTHLY_USD } from "./restaurant/restaurant.content.ts";
import en from "./restaurant/i18n/en.json";
import ar from "./restaurant/i18n/ar.json";
import syr from "./restaurant/i18n/syr.json";
import ku from "./restaurant/i18n/ku.json";

export const SITE = "https://fasolya.com";
export const siteViewport: Viewport = { width: "device-width", initialScale: 1, viewportFit: "cover" };
const WORDS: Record<Language, Record<string, string>> = { en, ar, syr, ku };
export const SITE_LANGUAGES = Object.keys(LANGUAGES) as Language[];

/** A language's address: Arabic, the apps' default, is fasolya.com itself. */
export const pathFor = (l: Language) => (l === "ar" ? "/" : `/${l}/`);

const titleOf = (w: Record<string, string>) => `Fasolya — ${w["hero.title"]}`;
const lineOf = (w: Record<string, string>) => `${w["hero.line"]} ${w["fact.free"]} · ${w["fact.card"]} · ${w["fact.password"]}`;

/** The picture of a shared link (og.png/route.tsx), 1200×630 as every link reader draws it whole. */
const PICTURE = { url: "/og.png", width: 1200, height: 630, alt: "Fasolya" };

/** The four versions and the one Google shows a visitor whose language is none of them (x-default: Arabic). */
const alternates = Object.fromEntries([...SITE_LANGUAGES.map((l) => [l, pathFor(l)]), ["x-default", "/"]]);

export function siteMetadata(lang: Language): Metadata {
  const w = WORDS[lang];
  return {
    metadataBase: new URL(SITE),
    title: titleOf(w),
    description: lineOf(w),
    applicationName: "Fasolya",
    icons: { icon: "/icon.svg", apple: "/apple-touch-icon.png" },
    alternates: { canonical: pathFor(lang), languages: alternates },
    openGraph: { type: "website", siteName: "Fasolya", url: pathFor(lang), title: titleOf(w), description: lineOf(w),
      locale: { ar: "ar_IQ", en: "en_US", syr: "syr_IQ", ku: "ckb_IQ" }[lang], images: [PICTURE] },
    twitter: { card: "summary_large_image", title: titleOf(w), description: lineOf(w), images: [PICTURE.url] },
  };
}

/** What Fasolya is, for Google's rich results: an app for businesses, free on the shop's own computer or one monthly
 *  price for everything (SUBSCRIPTION RULE), with its features by name. As text for a <script type="application/ld+json">;
 *  "<" is escaped so no word can close the script. */
export function siteData(lang: Language): string {
  const w = WORDS[lang];
  const data = {
    "@context": "https://schema.org",
    "@type": "SoftwareApplication",
    name: "Fasolya",
    url: SITE + pathFor(lang),
    inLanguage: lang,
    description: lineOf(w),
    applicationCategory: "BusinessApplication",
    operatingSystem: "Web, Android, iOS, Windows, macOS, Linux",
    image: `${SITE}/og.png`,
    featureList: FEATURES.map((f) => w[`feature.${f}.title`]),
    offers: [
      { "@type": "Offer", name: w["price.free.title"], price: "0", priceCurrency: "USD" },
      { "@type": "Offer", name: w["price.paid.title"], price: String(MONTHLY_USD), priceCurrency: "USD" },
    ],
    publisher: { "@type": "Organization", name: "Fasolya", url: SITE, logo: `${SITE}/icon-512.png`, email: "support@fasolya.com" },
  };
  return JSON.stringify(data).replace(/</g, "\\u003c");
}
