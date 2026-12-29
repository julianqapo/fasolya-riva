// apps/customer/app/places/places.logic.ts — Places, the customer app's home (go.fasolya.com): every place on Fasolya,
// pinned first (search_businesses), searched by name, link name or city, filtered by type, or nearest first ("Near me": the phone's own
// point, used for this search only, never saved: BUSINESS DIRECTORY RULE). 30 a page, the next 30 when the list's end
// comes into view. Pinning is saved at once. Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { errorCode } from "@fasolya/services/errors";
import type { Place } from "@fasolya/services/customer";
import { useToast } from "@fasolya/ui/components/Toast";
import { useWhenOnline } from "../online.ts";
import { useOnReturn } from "../on-return.ts";

/** The type chips, in the studio's order: All, Restaurants, Hotels, Clinics, Shops (business_type.name). */
export const TYPES = ["", "restaurant", "hotel", "clinic", "retailer"] as const;
const KNOWN = ["OFFLINE", "TIMEOUT", "LOGIN_AGAIN", "INVALID_VALUE", "NOT_FOUND", "NO_PERMISSION", "CUSTOMER_INACTIVE", "NO_LOCATION",
  "BUSINESS_CLOSED"];   // pinning a place that closed while the list was open
export const placesErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export function usePlaces(t: (k: string) => string) {
  const { places } = useCustomerServices();
  const toast = useToast();
  const [text, setText] = useState("");
  const [type, setType] = useState<string>("");
  const [near, setNear] = useState<{ latitude: number; longitude: number } | null>(null);
  const [list, setList] = useState<Place[]>([]);
  const [hasMore, setHasMore] = useState(false);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);   // the next 30 did not come: said at the end of the list, under the ones shown
  const asked = useRef(0);   // only the newest search's answer is shown (typing fast sends several)

  const load = useCallback(async (offset: number) => {
    const n = ++asked.current;
    setLoading(true); setError(null); setMoreError(null);
    if (!offset) setList([]);   // another search or type: its placeholders until its own places come, never the old list
    try {
      const r = await places.search({ text, type, near, offset });
      if (n !== asked.current) return;
      setList((old) => (offset ? [...old, ...r.results] : r.results));
      setHasMore(r.hasMore);
    } catch (e) { if (n === asked.current) (offset ? setMoreError : setError)(placesErrorKey(errorCode(e))); }
    finally { if (n === asked.current) setLoading(false); }
  }, [places, text, type, near]);

  // a new search waits 250ms after the last key, so typing "riva" is one request, not four
  useEffect(() => { const h = setTimeout(() => void load(0), text ? 250 : 0); return () => clearTimeout(h); }, [load, text]);
  useWhenOnline(!!error, () => void load(0));
  useOnReturn(() => { if (error) void load(0); });

  const pinning = useRef<Set<number>>(new Set());
  const pin = useCallback(async (p: Place) => {
    if (pinning.current.has(p.id)) return;
    pinning.current.add(p.id);
    const on = !p.pinned;
    setList((l) => l.map((x) => (x.id === p.id ? { ...x, pinned: on } : x)));   // at once; undone if it fails
    try { await places.pin(p.id, on); toast(t(on ? "pinned" : "unpinned").replace("{name}", p.name)); }
    catch (e) { setList((l) => l.map((x) => (x.id === p.id ? { ...x, pinned: !on } : x))); toast(t(placesErrorKey(errorCode(e))), "danger"); }
    finally { pinning.current.delete(p.id); }
  }, [places, toast, t]);

  const toggleNear = useCallback(() => {
    if (near) { setNear(null); return; }
    if (!navigator.geolocation) { toast(t(placesErrorKey("NO_LOCATION")), "danger"); return; }
    navigator.geolocation.getCurrentPosition((pos) => setNear({ latitude: pos.coords.latitude, longitude: pos.coords.longitude }),
      () => toast(t(placesErrorKey("NO_LOCATION")), "danger"), { timeout: 10_000, maximumAge: 300_000 });
  }, [near, toast, t]);

  return { text, setText, type, setType, near: !!near, toggleNear, list, hasMore, loading, error, moreError,
    /** The next 30: by itself at the end of the list, or Try again there after it failed. */
    more: () => { if (hasMore && !loading) void load(list.length); }, retry: () => void load(0), pin, clear: () => setText("") };
}
export type PlacesState = ReturnType<typeof usePlaces>;
