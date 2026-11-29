"use client";
// apps/staff/app/unknown-address/unknown-address.logic.ts — the "Page not found" page's state: which address was asked
// for, and the way out to Fasolya's website (owner, 2026-11-29). No JSX, no styles, no data access: nothing to load.
import { useCallback, useEffect, useState } from "react";
import { askedAddress } from "./unknown-address.address.ts";
import { isUnknownAddress } from "../auth-gate.paths.ts";
import { BUSINESS_TYPES } from "../../business-types/index.ts";

/** Fasolya's website: it links to each business type's app and to the customer app. */
export const WEBSITE = "https://fasolya.com";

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
