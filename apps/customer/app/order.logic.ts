// apps/customer/app/order.logic.ts — a place's menu and the order being built from it, the same on the place's page and
// the table page's Menu tab: the place (get_business), its dishes (get_menu, photos signed for an hour), where the
// customer sits (get_my_seat), the basket kept on this device for this place (sessionStorage: a refresh keeps it), how
// they order (at their table, which sends only once seated there; takeaway; delivery with a saved phone and address), and sending it
// (checkout_order through the cloud API, one request key per order so "Try again" never orders twice: REQUEST KEY RULE).
// Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { DbError, errorCode } from "@fasolya/services/errors";
import type { Address, Contact, Dish, OrderType, PlaceInfo, Seat } from "@fasolya/services/customer";
import { useSession } from "./session.tsx";
import { newRequestKey } from "@fasolya/services/request-key";

const KNOWN = ["OFFLINE", "TIMEOUT", "NOT_FOUND", "BUSINESS_CLOSED", "NOT_SEATED", "PRODUCT_UNAVAILABLE", "PRICE_MISSING", "INVALID_VALUE",
  "TOO_MANY_ITEMS", "QUANTITY_DECIMALS", "NO_PERMISSION", "CUSTOMER_INACTIVE", "NO_DELIVERY_DETAILS"];
export const orderErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** The basket: dish id → how many. */
type Basket = Record<number, number>;
const basketKey = (slug: string) => `fasolya:basket:${slug}`;

export function useOrder(slug: string, opts: { atTable?: boolean } = {}) {
  const { place: svc, account } = useCustomerServices();
  const { session } = useSession();
  const [place, setPlace] = useState<PlaceInfo | null | undefined>(undefined);   // undefined = loading, null = no such link
  const [dishes, setDishes] = useState<Dish[]>([]);
  const [photos, setPhotos] = useState<Record<string, string>>({});
  const [seat, setSeat] = useState<Seat | null>(null);
  const [contacts, setContacts] = useState<Contact[]>([]);
  const [addresses, setAddresses] = useState<Address[]>([]);
  const [basket, setBasket] = useState<Basket>({});
  const [kind, setKindValue] = useState<OrderType>(opts.atTable ? "on_site" : "takeaway");
  const [section, setSection] = useState(0);   // 0 = All
  const [error, setError] = useState<string | null>(null);
  const [sending, setSending] = useState(false);
  const key = useRef<string>(newRequestKey());
  const busy = useRef(false);
  const signedIn = !!session?.profile;

  const load = useCallback(async () => {
    setError(null);
    try {
      const p = await svc.get(slug);
      setPlace(p);
      if (!p || p.isClosed) return;
      const ds = await svc.menu(p.id);
      setDishes(ds);
      if (signedIn) {
        const [s, c, a, ph] = await Promise.all([svc.seat(), account.contacts(), account.addresses(), svc.photos(ds.flatMap((d) => d.photos.slice(0, 1)))]);
        setSeat(s); setContacts(c); setAddresses(a); setPhotos(ph);
        if (s?.idBusiness === p.id && !opts.atTable) setKindValue("on_site");
      }
    } catch (e) { setError(orderErrorKey(errorCode(e))); if (place === undefined) setPlace(null); }
  }, [svc, account, slug, signedIn, opts.atTable]);   // eslint-disable-line react-hooks/exhaustive-deps
  useEffect(() => { void load(); }, [load]);

  // the basket is kept on this device for this place, so a refresh or a look at another page keeps it
  useEffect(() => { try { setBasket(JSON.parse(sessionStorage.getItem(basketKey(slug)) ?? "{}")); } catch { /* none */ } }, [slug]);
  const save = (b: Basket) => { setBasket(b); try { sessionStorage.setItem(basketKey(slug), JSON.stringify(b)); } catch { /* full or private */ } };

  const seatedHere = !!place && seat?.idBusiness === place.id;
  // a restaurant always offers "At my table" (as designed); it sends only once the customer sits here (scanned its QR code)
  const kinds: OrderType[] = opts.atTable ? ["on_site"] : [...(place?.type === "restaurant" ? ["on_site" as const] : []), "takeaway", "delivery"];
  const atTable = !!opts.atTable || seatedHere;
  const lines = useMemo(() => dishes.filter((d) => basket[d.id] > 0).map((d) => ({ dish: d, quantity: basket[d.id] })), [dishes, basket]);
  const count = lines.reduce((a, l) => a + l.quantity, 0);
  const total = lines.reduce((a, l) => a + l.quantity * l.dish.price, 0);
  const sections = useMemo(() => {
    const seen = new Map<number, Dish["section"]>();
    for (const d of dishes) if (!seen.has(d.idSection)) seen.set(d.idSection, d.section);
    return [...seen.entries()].map(([id, name]) => ({ id, name, count: dishes.filter((d) => d.idSection === id).length }));
  }, [dishes]);
  const contact = contacts[0] ?? null, address = addresses[0] ?? null;
  const canOrder = !!place && place.takesOrders && count > 0 && (kind !== "delivery" || (!!contact && !!address))
    && (kind !== "on_site" || atTable);

  const send = useCallback(async (): Promise<boolean> => {
    if (!place || busy.current) return false;
    if (kind === "delivery" && (!contact || !address)) { setError(orderErrorKey("NO_DELIVERY_DETAILS")); return false; }
    if (kind === "on_site" && !atTable) { setError(orderErrorKey("NOT_SEATED")); return false; }
    busy.current = true; setSending(true); setError(null);
    try {
      await svc.checkout(key.current, place.id, lines.map((l) => ({ idProduct: l.dish.id, quantity: l.quantity })), kind,
        kind === "delivery" ? contact!.id : null, kind === "delivery" ? address!.id : null);
      save({});
      key.current = newRequestKey();   // the next order is a new one
      return true;
    } catch (e) { setError(orderErrorKey(e instanceof DbError ? e.code : errorCode(e))); return false; }   // the basket stays
    finally { busy.current = false; setSending(false); }
  }, [place, kind, contact, address, lines, svc]);   // eslint-disable-line react-hooks/exhaustive-deps

  return {
    place, dishes, photos, sections, section, setSection, seat, seatedHere, atTable, signedIn,
    basket, count, total, lines, kinds, kind, setKind: (k: OrderType) => { setKindValue(k); setError(null); },
    contact, address, canOrder, sending, error, retry: load, send,
    add: (id: number) => save({ ...basket, [id]: (basket[id] ?? 0) + 1 }),
    remove: (id: number) => save({ ...basket, [id]: Math.max(0, (basket[id] ?? 0) - 1) }),
  };
}
export type OrderState = ReturnType<typeof useOrder>;
