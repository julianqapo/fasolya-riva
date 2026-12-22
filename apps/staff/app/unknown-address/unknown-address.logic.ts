"use client";
// apps/staff/app/unknown-address/unknown-address.logic.ts — the "Page not found" page's state: which address was asked
// for, and the way out to Fasolya's website (owner, 2026-11-29). No JSX, no styles, no data access: nothing to load.
import { useCallback, useEffect, useState } from "react";
import type { Language } from "@fasolya/ui/i18n";
import { askedAddress } from "./unknown-address.address.ts";
import { isUnknownAddress } from "../auth-gate.paths.ts";
import { BUSINESS_TYPES } from "../../business-types/index.ts";

/** Fasolya's website: it links to each business type's app and to the customer app, and has the shop PC's installers
 *  (downloadPage). The development copy opens dev.fasolya.com (NEXT_PUBLIC_WEBSITE_URL, Vercel's Preview value). */
export const WEBSITE = (process.env.NEXT_PUBLIC_WEBSITE_URL || "https://fasolya.com").replace(/\/+$/, "");

/** The website's Download window in the app's language (Arabic is the website's /): from the login page and Settings. */
export const downloadPage = (language: Language) => `${WEBSITE}/${language === "ar" ? "" : `${language}/`}#download`;

export type UnknownAddressState = { address: string | null; openWebsite: () => void };

export function useUnknownAddress(): UnknownAddressState {
  // read after the first frame: the page is built without an address, and the first frame must match the built file
  const [address, setAddress] = useState<string | null>(null);
  useEffect(() => {
    const host = window.location.hostname;
    setAddress(askedAddress(window.location.search, host, isUnknownAddress(host, Object.keys(BUSINESS_TYPES))));
  }, []);
  const openWebsite = useCallback(() => window.location.assign(WEBSITE), []);
  return { address, openWebsite };
}
