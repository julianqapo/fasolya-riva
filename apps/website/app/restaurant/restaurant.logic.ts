// apps/website/app/restaurant/restaurant.logic.ts — fasolya.com for restaurants: which part of the page is shown (Home,
// Features, Apps, Price), which group of features and which feature is open, the theme-and-language window and the
// privacy window (opened by fasolya.com/#privacy too), and the Download window (fasolya.com/#download: the shop computer's installers, read
// from the public release list only when it opens: download.ts). Apart from that list the website reads and writes
// nothing (CLAUDE.md section 1: no login, no database); everything it says is in its i18n files, and its two links go to
// the apps themselves. No JSX, no styles. The features and the price are in
// restaurant.content.ts, which the server reads too (site.ts: what Google is told about the site).
"use client";
import { useEffect, useState } from "react";
import { FEATURE_GROUPS, GROUPS, type Feature, type Group } from "./restaurant.content.ts";
import { askAndroidApp } from "@fasolya/ui/android-app";
import type { AndroidApp } from "@fasolya/ui/install-state";
import { bucketFile, readReleasesResponse, type DownloadProblem, type Installers } from "./download.ts";

export { FEATURE_GROUPS, FEATURES, GROUPS, MONTHLY_USD, type Feature, type Group } from "./restaurant.content.ts";

/** The two apps a restaurant uses (CLAUDE.md section 1, Web addresses). The development copy dev.fasolya.com is built
 *  with the development copies' addresses (Vercel's Preview values), so its links never open the live apps. */
export const LINKS = {
  staff: process.env.NEXT_PUBLIC_STAFF_URL || "https://restaurant.fasolya.com",   // the owner and staff: sign up, menu, orders, kitchen, stock
  customer: process.env.NEXT_PUBLIC_CUSTOMER_URL || "https://go.fasolya.com",    // the restaurant's customers: order, follow the order, chat, gifts
} as const;

export const SECTIONS = ["home", "features", "apps", "price"] as const;
export type Section = (typeof SECTIONS)[number];

/** What the free version on the shop computer has, and what the subscription adds (SUBSCRIPTION RULE: the local version
 *  is free and always works fully; the cloud is what is paid for). Keys `price.free.<n>` and `price.paid.<n>`. */
export const FREE_LINES = 4;
export const PAID_LINES = 7;

export function useRestaurantPage() {
  const [section, setSection] = useState<Section>("home");
  // the page scrolls as one (owner, 2026-12-13): another part starts at its top, not where the last one was scrolled to
  useEffect(() => { try { window.scrollTo({ top: 0 }); } catch { /* no window while the page is built */ } }, [section]);
  const [group, setGroup] = useState<Group>(GROUPS[0]);
  const [feature, setFeature] = useState<Feature>(FEATURE_GROUPS[GROUPS[0]][0]);
  const [featureOpen, setFeatureOpen] = useState(false);   // the phone opens a feature in a sheet
  const [choicesOpen, setChoicesOpen] = useState(false);
  const [privacyOpen, setPrivacyOpen] = useState(false);
  const [downloadOpen, setDownloadOpen] = useState(false);
  // two windows have an address of their own (and /en/#…), so they can be linked to: #privacy, since Google's Analytics
  // terms ask the site to post what it counts (owner, 2026-12-12), and #download, which the staff app's Settings opens
  useEffect(() => {
    const fromAddress = () => { setPrivacyOpen(location.hash === "#privacy"); setDownloadOpen(location.hash === "#download"); };
    fromAddress();
    addEventListener("hashchange", fromAddress);
    return () => removeEventListener("hashchange", fromAddress);
  }, []);
  // the Download window: the list is asked for each time it opens, never on page load, so a visitor who does not open it
  // reaches nobody but the website (the privacy window says so); a newer release is seen without reloading the page
  const [installers, setInstallers] = useState<Installers | null>(null);
  const [downloadProblem, setDownloadProblem] = useState<DownloadProblem | null>(null);
  const [downloadTry, setDownloadTry] = useState(0);
  useEffect(() => {
    if (!downloadOpen) return;
    const cloud = process.env.NEXT_PUBLIC_SUPABASE_URL;
    setInstallers(null); setDownloadProblem(null);
    if (!cloud) { setDownloadProblem("none"); return; }   // a build with no cloud address has nothing to link to
    let closed = false;   // an answer that comes after the window closed is dropped
    const stop = new AbortController();
    const late = setTimeout(() => stop.abort(), 15_000);   // no endless loading (CLAUDE.md section 9)
    fetch(bucketFile(cloud, "releases.json"), { cache: "no-store", signal: stop.signal })
      // 400/404: the bucket has no list yet (nothing released); 5xx/429 throws so the visitor sees a temporary error with Retry
      .then((r) => readReleasesResponse(r, cloud))
      .then((found) => { if (!closed) { if (found) setInstallers(found); else setDownloadProblem("none"); } })
      .catch(() => { if (!closed) setDownloadProblem("offline"); })
      .finally(() => clearTimeout(late));
    return () => { closed = true; clearTimeout(late); stop.abort(); };
  }, [downloadOpen, downloadTry]);
  // the Android app for the shop's tablets, in the same window once one is published (owner, 2026-12-22); without it the window is as before
  const [android, setAndroid] = useState<AndroidApp | null>(null);
  useEffect(() => {
    setAndroid(null);
    return downloadOpen ? askAndroidApp(process.env.NEXT_PUBLIC_SUPABASE_URL, null, setAndroid) : undefined;
  }, [downloadOpen, downloadTry]);
  // the address follows the window, so a copied link opens it and a reload after closing does not
  const clearAddress = () => history.replaceState(null, "", location.pathname + location.search);
  return {
    section, group, feature, featureOpen, choicesOpen, privacyOpen, downloadOpen, installers, downloadProblem, android,
    retryDownload: () => setDownloadTry((n) => n + 1),
    show: (s: Section) => setSection(s),
    showGroup: (g: Group) => { setGroup(g); setFeature(FEATURE_GROUPS[g][0]); },   // a new group opens its first feature
    pick: (f: Feature) => { setFeature(f); setFeatureOpen(true); },
    closeFeature: () => setFeatureOpen(false),
    openChoices: () => setChoicesOpen(true),
    closeChoices: () => setChoicesOpen(false),
    openPrivacy: () => { history.replaceState(null, "", "#privacy"); setPrivacyOpen(true); },
    openDownload: () => { history.replaceState(null, "", "#download"); setDownloadOpen(true); },
    closeDownload: () => { clearAddress(); setDownloadOpen(false); },
    closePrivacy: () => { clearAddress(); setPrivacyOpen(false); },
  };
}
export type PageState = ReturnType<typeof useRestaurantPage>;
