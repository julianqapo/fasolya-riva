// apps/customer/app/order.logic.ts — a place's menu and the order being built from it, the same on the place's page and
// the table page's Menu tab: the place (get_business), its dishes (get_menu, photos signed for an hour, for visitors too:
// 0190), where the
// customer sits (get_my_seat), the basket kept on this device for this place (sessionStorage: a refresh keeps it), how
// they order (at their table, which sends only once seated there; takeaway; delivery, with the phone and the address the customer chooses for
// this order in their windows, never picked for them: owner, 2026-12-01; a new one can be added there), a note
// for the kitchen on each dish ("no onions", kept on the device with the basket, written in its window), and sending it
// (checkout_order through the cloud API, one request key per order so "Try again" never orders twice: REQUEST KEY RULE).
// Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { DbError, errorCode } from "@fasolya/services/errors";
import type { Address, Contact, Dish, OrderType, PlaceInfo, Seat } from "@fasolya/services/customer";
import { useSession } from "./session.tsx";
import { newRequestKey } from "@fasolya/services/request-key";
import { notesFor, NOTE_MAX, type Basket, type Notes } from "./order.notes.ts";
import { menuChanges } from "./order.fresh.ts";
import { orderKey, nextOrderKey } from "./order.key.ts";
import { useNewContact } from "./contact.logic.ts";
import { useWhenOnline } from "./online.ts";
import { useOnReturn } from "./on-return.ts";
import { typeOf } from "../business-types/index.ts";
import { profileComplete } from "@fasolya/services/customer";

const KNOWN = ["OFFLINE", "TIMEOUT", "LOGIN_AGAIN", "NOT_FOUND", "BUSINESS_CLOSED", "NOT_SEATED", "PRODUCT_UNAVAILABLE", "COST_MISSING", "PRICE_MISSING", "INVALID_VALUE",
  "TOO_MANY_ITEMS", "TOO_MANY_ORDERS", "QUANTITY_DECIMALS", "QUANTITY_WHOLE", "NO_PERMISSION", "CUSTOMER_INACTIVE", "NO_DELIVERY_DETAILS", "PHONE_REQUIRED", "ADDRESS_REQUIRED",
  "NUMBER_TOO_BIG", "SUBSCRIPTION_EXPIRED"];
export const orderErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** What a send answered: sent; already sent before (its reply was lost, then the order changed: REQUEST_KEY_REUSED); or not sent. */
export type Sent = "sent" | "already" | false;
// a dish the place no longer sells as the menu showed it (checkout_order): the menu is read again and the dish is named
const GONE_CODES = ["PRODUCT_UNAVAILABLE", "COST_MISSING", "PRICE_MISSING"];
/** The window open to choose this delivery's phone or address. */
export type DeliverWindow = null | "phone" | "address";

const basketKey = (slug: string) => `fasolya:basket:${slug}`;
const notesKey = (slug: string) => `fasolya:notes:${slug}`;
const kindKey = (slug: string) => `fasolya:kind:${slug}`;   // only while the login is open (keepKind)
const viewKey = (slug: string) => `fasolya:menu-view:${slug}`;   // the customer's own choice of list or cards, kept on the device

/** How the dishes are drawn: rows (name and line beside a small photo) or cards (the photo on top, as many in a row as fit). */
export type MenuView = "rows" | "cards";
/** The first view of a menu: cards when at least half its dishes have a photo, else rows (owner, 2026-12-07). Why: cards
 *  show photos large, but a menu of letter tiles in cards is a wall of grey squares. */
export const autoView = (dishes: Pick<Dish, "photos">[]): MenuView =>
  dishes.length && dishes.filter((d) => d.photos.length > 0).length * 2 >= dishes.length ? "cards" : "rows";

export function useOrder(slug: string, opts: { atTable?: boolean } = {}) {
  const { place: svc, account } = useCustomerServices();
  const { session } = useSession();
  const [place, setPlace] = useState<PlaceInfo | null | undefined>(undefined);   // undefined = loading, null = no such link
  const [dishes, setDishes] = useState<Dish[]>([]);
  const [menuRead, setMenuRead] = useState(false);   // the menu was read: no dishes then means the place has none yet
  const [photos, setPhotos] = useState<Record<string, string>>({});
  const [seat, setSeat] = useState<Seat | null>(null);
  const [contacts, setContacts] = useState<Contact[]>([]);
  const [addresses, setAddresses] = useState<Address[]>([]);
  const [basket, setBasket] = useState<Basket>({});
  const [notes, setNotes] = useState<Notes>({});
  const [noteFor, setNoteFor] = useState<number | null>(null);   // the dish whose note window is open
  const [noteDraft, setNoteDraft] = useState("");
  // where its window was opened: under the dish on the menu, or in the order (each draws its own window; only that one opens)
  const [noteFrom, setNoteFrom] = useState<"menu" | "order">("order");
  // the delivery's phone and address: none until the customer taps one (owner, 2026-12-01: "the app should not pick
  // anything"). Why: picking the first saved one sent Lana's lunch to her home while she was at work.
  const [contactId, setContactId] = useState<number | null>(null);
  const [addressId, setAddressId] = useState<number | null>(null);
  const [deliverWin, setDeliverWin] = useState<DeliverWindow>(null);
  const [deliverError, setDeliverError] = useState<string | null>(null);
  const [adding, setAdding] = useState(false);
  const addingRef = useRef(false);
  const fresh = useNewContact(deliverWin === "address");
  const [kind, setKindValue] = useState<OrderType>(opts.atTable ? "on_site" : "takeaway");
  const [section, setSection] = useState(0);   // 0 = All
  const [viewer, setViewer] = useState<{ id: number; index: number } | null>(null);   // the dish whose photos are shown big
  const [viewChosen, setViewChosen] = useState<MenuView | null>(null);   // null = the menu decides (autoView)
  useEffect(() => { try { const v = localStorage.getItem(viewKey(slug)); setViewChosen(v === "rows" || v === "cards" ? v : null); } catch { /* private */ } }, [slug]);
  const chose = useRef(false);   // the customer picked how they order: a later read never changes it
  const [error, setError] = useState<string | null>(null);   // why the order was not sent
  const [loadError, setLoadError] = useState<string | null>(null);   // why the place or its menu could not be read
  // what the menu read again changed in the order, said in place of an error until the customer changes the order or sends
  // it: the dishes taken out (no longer served) and the ones with another price (order.fresh.ts)
  const [changed, setChanged] = useState<{ gone: Dish[]; repriced: Dish[] } | null>(null);
  const [sending, setSending] = useState(false);
  const key = useRef<string>("");   // this order's request key, kept on the device with the basket (order.key.ts), read below
  const busy = useRef(false);
  const asked = useRef(0);
  const menuAsked = useRef(0);
  const signedIn = profileComplete(session?.profile);   // the name step done (0291): before it, ordering goes to the login page

  // navigating to another place starts fresh (never showing the previous place's menu); signing out clears personal lists
  useEffect(() => {
    asked.current++; menuAsked.current++;
    setPlace(undefined); setDishes([]); setMenuRead(false); setPhotos({}); setSection(0); setChanged(null); setError(null);
    setLoadError(null); setDeliverWin(null); setDeliverError(null); setNoteFor(null); setViewer(null); setContactId(null); setAddressId(null);
    chose.current = false;
  }, [slug]);
  useEffect(() => {
    if (!signedIn) { setSeat(null); setContacts([]); setAddresses([]); setContactId(null); setAddressId(null); }
  }, [signedIn]);

  const load = useCallback(async () => {
    const n = ++asked.current;
    setLoadError(null);
    try {
      const p = await svc.get(slug);
      if (n !== asked.current) return;
      setPlace(p);
      if (!p || p.isClosed) return;
      const ds = await svc.menu(p.id);
      if (n !== asked.current) return;
      setDishes(ds); setMenuRead(true);
      // every photo of every dish (a card slides through them, the big view shows them all), also for a visitor who is not
      // signed in: each at its public address (0224)
      const shots = svc.photos(ds.flatMap((d) => d.photos)).then((m) => { if (n === asked.current) setPhotos(m); }, () => {});   // no photo: the dish's letter tile
      if (signedIn) {
        const [s, c, a] = await Promise.all([svc.seat(), account.contacts(), account.addresses()]);
        if (n !== asked.current) return;
        setSeat(s); setContacts(c); setAddresses(a);
        if (s?.idBusiness === p.id && !opts.atTable && !chose.current) setKindValue("on_site");
      }
      await shots;
    } catch (e) { if (n === asked.current) setLoadError(orderErrorKey(errorCode(e))); }   // a place not read stays undefined: null means nobody has this link
  }, [svc, account, slug, signedIn, opts.atTable]);
  useEffect(() => { void load(); }, [load]);
  useWhenOnline(!!loadError, load);
  // The menu read again, quietly: what is on screen stays if it cannot be read. Why (review, 2026-12-23): it was read once
  // when the page opened, so a customer at a table all evening ordered from the menu of 19:30 at 21:00
  const idPlace = place && !place.isClosed ? place.id : null;
  const menuAgain = useCallback(async (): Promise<Dish[] | null> => {
    if (idPlace === null) return null;
    const n = ++menuAsked.current, loadAt = asked.current;
    try {
      const ds = await svc.menu(idPlace);
      if (n !== menuAsked.current || loadAt !== asked.current) return null;
      setDishes(ds); setMenuRead(true);
      void svc.photos(ds.flatMap((d) => d.photos)).then((m) => { if (n === menuAsked.current && loadAt === asked.current) setPhotos(m); }, () => {});
      return ds;
    } catch { return null; }
  }, [svc, idPlace]);
  // the page looked at again (the phone unlocked, back from another app): refresh place status, seat and menu quietly
  useOnReturn(() => {
    if (busy.current) return;
    if (loadError) { void load(); return; }
    const loadAt = asked.current;
    void svc.get(slug).then((p) => { if (loadAt === asked.current && p) setPlace(p); }, () => undefined);
    if (signedIn) void svc.seat().then((s) => { if (loadAt === asked.current) setSeat(s); }, () => undefined);
    void menuAgain();
  });

  // the basket is kept on this device for this place, so a refresh or a look at another page keeps it
  useEffect(() => {
    try { setBasket(JSON.parse(sessionStorage.getItem(basketKey(slug)) ?? "{}")); } catch { /* none */ }
    try { setNotes(JSON.parse(sessionStorage.getItem(notesKey(slug)) ?? "{}")); } catch { /* none */ }
    // the basket's own key comes back with it, so an order whose answer was lost is never sent twice after a reload
    key.current = orderKey(() => sessionStorage, slug, newRequestKey);
    try {   // back from the login: Delivery chosen before it is still Delivery
      const k = sessionStorage.getItem(kindKey(slug));
      sessionStorage.removeItem(kindKey(slug));
      if (!opts.atTable && (k === "on_site" || k === "takeaway" || k === "delivery")) { chose.current = true; setKindValue(k); }
    } catch { /* none */ }
  }, [slug, opts.atTable]);
  /** A new key for the next order, once this one was sent; a device whose storage is blocked keeps it in memory. */
  const renewKey = () => { key.current = nextOrderKey(() => sessionStorage, slug, newRequestKey); };
  const keep = (k: string, v: unknown) => { try { sessionStorage.setItem(k, JSON.stringify(v)); } catch { /* full or private */ } };
  /** The basket and its notes change together, so a dish taken out of the order takes its note with it. */
  const save = (b: Basket, n: Notes = notes) => { const kept = notesFor(b, n); setBasket(b); setNotes(kept); keep(basketKey(slug), b); keep(notesKey(slug), kept); };

  const seatedHere = !!place && seat?.idBusiness === place.id;
  // a restaurant always offers "At my table" (as designed); it sends only once the customer sits here (scanned its QR code)
  const kinds: OrderType[] = opts.atTable ? ["on_site"] : [...((place && typeOf(place.type)?.orderTypes) ?? [])];
  const atTable = !!opts.atTable || seatedHere;
  const lines = useMemo(() => dishes.filter((d) => basket[d.id] > 0).map((d) => ({ dish: d, quantity: basket[d.id] })), [dishes, basket]);
  const count = lines.reduce((a, l) => a + l.quantity, 0);
  const total = lines.reduce((a, l) => a + l.quantity * l.dish.price, 0);
  const sections = useMemo(() => {
    const seen = new Map<number, Dish["section"]>();
    for (const d of dishes) if (!seen.has(d.idSection)) seen.set(d.idSection, d.section);
    return [...seen.entries()].map(([id, name]) => ({ id, name, count: dishes.filter((d) => d.idSection === id).length }));
  }, [dishes]);
  // if the chosen section was removed or turned off during a quiet reload, fall back to All so the menu never looks blank
  useEffect(() => { if (section !== 0 && !sections.some((s) => s.id === section)) setSection(0); }, [section, sections]);
  const contact = contacts.find((c) => c.id === contactId) ?? null, address = addresses.find((a) => a.id === addressId) ?? null;
  // a visitor's Add asks them to sign in first ([slug].visitor.ts), so only a basket kept from before signing out reaches
  // Place order without an account: it sends them to sign in, and back here to choose (they have none yet)
  const canOrder = !!place && place.takesOrders && count > 0 && (kind !== "delivery" || !signedIn || (!!contact && !!address))
    && (kind !== "on_site" || atTable);

  /** The menu read again and the order compared with it (order.fresh.ts): true when a dish of the order is gone or has
   *  another price. Then the gone ones are taken out of the order, the screen shows the new prices and total, the customer
   *  is told which dishes, and nothing is sent: they look, and tap again. A menu that cannot be read changes nothing (the
   *  order goes, and the place's own checks answer). */
  const menuMoved = async (): Promise<boolean> => {
    const fresh = await menuAgain();
    const c = fresh && menuChanges(lines.map((l) => ({ id: l.dish.id, price: l.dish.price })), fresh);
    if (!fresh || !c) return false;
    if (c.gone.length) save(Object.fromEntries(Object.entries(basket).filter(([id]) => !c.gone.includes(Number(id)))));
    setChanged({ gone: lines.filter((l) => c.gone.includes(l.dish.id)).map((l) => l.dish), repriced: fresh.filter((d) => c.repriced.includes(d.id)) });
    return true;
  };
  const send = useCallback(async (): Promise<Sent> => {
    if (!place || busy.current || !key.current) return false;   // no key yet: the basket is not read yet either
    if (kind === "delivery" && (!contact || !address)) { setError(orderErrorKey("NO_DELIVERY_DETAILS")); return false; }
    if (kind === "on_site" && !atTable) { setError(orderErrorKey("NOT_SEATED")); return false; }
    busy.current = true; setSending(true); setError(null); setChanged(null);
    try {
      // the menu as it is now, before anything is sent: the customer orders only at the prices their screen shows
      // (SHOWN PRICE RULE takes the price at the moment of ordering) and never a dish switched off meanwhile
      if (await menuMoved()) return false;
      await svc.checkout(key.current, place.id, lines.map((l) => ({ idProduct: l.dish.id, quantity: l.quantity, note: notes[l.dish.id] })), kind,
        kind === "delivery" ? contact!.id : null, kind === "delivery" ? address!.id : null);
      save({}, {}); renewKey();   // the next order is a new one
      return "sent";
    } catch (e) {
      const code = e instanceof DbError ? e.code : errorCode(e);
      // the first try reached the place but its reply was lost, and the order changed before "Try again": that order is
      // already on its way, so this basket is not sent a second time; the customer sees it in Orders
      if (code === "REQUEST_KEY_REUSED") { save({}, {}); renewKey(); return "already"; }
      // a dish switched off in the second between the look above and the order: the same look again names it
      if (GONE_CODES.includes(code) && await menuMoved()) return false;
      setError(orderErrorKey(code)); return false;   // the basket stays
    }
    finally { busy.current = false; setSending(false); }
  }, [place, kind, contact, address, lines, notes, svc, basket, menuAgain]);   // eslint-disable-line react-hooks/exhaustive-deps

  return {
    place, dishes, menuRead, photos, sections, section, setSection,
    /** List or cards: the customer's choice for this place, kept on the device; until they choose, autoView. */
    view: viewChosen ?? autoView(dishes),
    setView: (v: MenuView) => { setViewChosen(v); try { localStorage.setItem(viewKey(slug), v); } catch { /* private mode: this visit only */ } },
    /** The big view of a dish's photos: which dish and which photo it opens on; swiped there, closed with Close. */
    viewer, openPhotos: (id: number, index: number) => setViewer({ id, index }), closePhotos: () => setViewer(null),
    seat, seatedHere, atTable, signedIn,
    basket, notes, count, total, lines, kinds, kind, setKind: (k: OrderType) => { chose.current = true; setKindValue(k); setError(null); },
    /** Just before the login opens: how they order is kept for the way back. Without it, Delivery came back as Takeaway. */
    keepKind: () => { if (chose.current) try { sessionStorage.setItem(kindKey(slug), kind); } catch { /* private */ } },
    contacts, addresses, contact, address, canOrder, sending, send, loadError, retry: load,
    /** Over Place order: why it was not sent, or why a later read failed while the menu shows. */
    error: error ?? (dishes.length ? loadError : null), changed,
    /** The windows that choose this delivery's phone and address: tap a saved one, or add a new one, which this order then
     *  uses (the customer typed it here for it). A failed add shows in the window and keeps what was typed. */
    deliverWin, deliverError, adding, fresh,
    openDeliver: (w: DeliverWindow) => { setDeliverError(null); fresh.reset(); setDeliverWin(w); },
    closeDeliver: () => { if (!addingRef.current) { fresh.reset(); setDeliverWin(null); } },
    choosePhone: (id: number) => { setContactId(id); setDeliverWin(null); setError(null); },
    chooseAddress: (id: number) => { setAddressId(id); setDeliverWin(null); setError(null); },
    addPhone: async () => {
      if (addingRef.current) return;
      addingRef.current = true; setAdding(true); setDeliverError(null);
      try {
        const before = new Set(contacts.map((c) => c.id)), list = await fresh.savePhone();
        if (list) { setContacts(list); setContactId(list.find((c) => !before.has(c.id))?.id ?? null); }
        else void load();
        setDeliverWin(null); setError(null);
      } catch (e) { setDeliverError(orderErrorKey(e instanceof DbError ? e.code : errorCode(e))); }
      finally { addingRef.current = false; setAdding(false); }
    },
    addAddress: async () => {
      if (addingRef.current) return;
      addingRef.current = true; setAdding(true); setDeliverError(null);
      try {
        const before = new Set(addresses.map((a) => a.id)), list = await fresh.saveAddress();
        if (list) { setAddresses(list); setAddressId(list.find((a) => !before.has(a.id))?.id ?? null); }
        else void load();
        setDeliverWin(null); setError(null);
      } catch (e) { setDeliverError(orderErrorKey(e instanceof DbError ? e.code : errorCode(e))); }
      finally { addingRef.current = false; setAdding(false); }
    },
    add: (id: number) => { setChanged(null); save({ ...basket, [id]: (basket[id] ?? 0) + 1 }); },
    remove: (id: number) => { setChanged(null); save({ ...basket, [id]: Math.max(0, (basket[id] ?? 0) - 1) }); },
    /** The note window of one dish: open with its note, type, Save (an empty note removes it), or close unsaved. Opened
     *  from the dish on the menu once it is in the order, or from the order itself (owner, 2026-12-07: the order is then
     *  only a last look). */
    noteFor: lines.find((l) => l.dish.id === noteFor)?.dish ?? null, noteDraft, noteFrom,
    openNote: (id: number, from: "menu" | "order" = "order") => { setNoteDraft(notes[id] ?? ""); setNoteFrom(from); setNoteFor(id); },
    setNoteDraft: (v: string) => setNoteDraft(v.slice(0, NOTE_MAX)),
    saveNote: () => { if (noteFor != null) save(basket, { ...notes, [noteFor]: noteDraft }); setNoteFor(null); },
    closeNote: () => setNoteFor(null),
  };
}
export type OrderState = ReturnType<typeof useOrder>;
