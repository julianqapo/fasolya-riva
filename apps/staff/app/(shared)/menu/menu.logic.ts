// apps/staff/app/(shared)/menu/menu.logic.ts — the Menu page's state and actions: the sections (All, then each, as chips),
// the products as a table loaded 50 at a time and sorted by the column tapped (the database sorts, pages and counts:
// list_menu_products, TABLE READ RULE), the product shown in the detail column, the menu's QR code (the business's own
// page go.fasolya.com/<slug>, for customers to scan and look without an account; Copy link, Download to print), the product form (name in the four languages, section, unit, kitchen or stock, price,
// cost, sold now), the product's photos (menu.photos.ts), the section window, removing, and the quick "sold now" switch in the list. Data only through
// useServices() (CLAUDE.md section 5). No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import type { MenuPage, MenuProduct, MenuSection, MenuSort, Unit } from "@fasolya/services/menu";
import type { SavedNote } from "@fasolya/services/settings";
import type { Sort } from "@fasolya/ui/components/Table";
import { pickText, type LocalText } from "@fasolya/services/text";
import { amountText, checkAmount, type Language } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { usePhotos } from "./menu.photos.ts";
import { newRequestKey } from "@fasolya/services/request-key";
import { joinPage, keepJoined } from "@fasolya/ui/table-pages";
import { menuHelp } from "./menu.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";
import { useSession } from "../../session.tsx";
import { placeLink } from "../../customer-link.ts";
import { qrPng, saveFile } from "@fasolya/ui/qr-image";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (its i18n or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["PRODUCT_HAS_STOCK", "PRODUCT_ON_OPEN_BILL", "AMOUNT_DECIMALS", "NUMBER_TOO_BIG", "REQUEST_KEY_REUSED", "MAX_IMAGES", "UPLOAD_FAILED", "PHOTO_REQUIRED", "IMAGE_UNREADABLE", "IMAGE_TOO_BIG", "NAME_REQUIRED", "SECTION_REQUIRED", "SECTION_NOT_EMPTY", "SECTION_REMOVED", "PRICE_INVALID", "COST_INVALID", "PRICE_KEEP", "PRODUCT_LOCKED", "DESCRIPTION_TOO_LONG", "BARCODE_INVALID", "BARCODE_TAKEN",
  "NOT_FOUND", "NEGATIVE_VALUE", "INVALID_VALUE", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** What the product form holds while the person types: amounts as typed text, so nothing typed is ever lost. */
export type ProductForm = { idMenu: number | null; name: LocalText; description: LocalText; unit: Unit; isPrepared: boolean; isActive: boolean; price: string; cost: string;
  barcode: string };

const blank = (idMenu: number | null): ProductForm =>
  ({ idMenu, name: {}, description: {}, unit: "piece", isPrepared: true, isActive: true, price: "", cost: "", barcode: "" });
/** A text in every language, trimmed, empty ones left out, in one fixed order: two of them compare as plain JSON. */
export const cleanText = (d: LocalText): LocalText =>
  Object.fromEntries(Object.entries(d).map(([l, v]) => [l, v?.trim() ?? ""] as const).filter(([, v]) => v).sort(([a], [b]) => a.localeCompare(b)));
const hasName = (n: LocalText) => Object.values(n).some((v) => v?.trim());

export function useMenu(t: T, language: Language) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(menuHelp);
  const { db } = useServices();
  const toast = useToast();
  const [data, setData] = useState<Awaited<ReturnType<typeof db.menu.sections>> | null>(null);
  // the table: the pages loaded so far, as the database sorted them
  const [page, setPage] = useState<MenuPage | null>(null);
  const [pageError, setPageError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "name", descending: false });   // its arrow from the first load
  const [search, setSearch] = useState("");   // the search once typing pauses
  const [picked, setPicked] = useState<number | null>(null);   // the product in the detail column
  const asked = useRef(0);
  const moreSeq = useRef(0);
  const hasPage = useRef(false);
  const sectionsAsked = useRef(0);
  const hasSections = useRef(false);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [sectionId, setSectionId] = useState<number | null>(null);
  /** The filter: everything, only what can be sold now, or only what cannot (owner, 2026-12-13). */
  const [sale, setSale] = useState<"all" | "on" | "off">("all");
  const [query, setQuery] = useState("");
  const [editing, setEditing] = useState<number | "new" | null>(null);   // the product open in the form
  const [editingSnap, setEditingSnap] = useState<MenuProduct | null>(null);
  const [form, setForm] = useState<ProductForm>(blank(null));
  const [busy, setBusy] = useState(false);                                // one tap = one request
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const [problem, setProblem] = useState<string | null>(null);
  const [switching, setSwitching] = useState<Set<number>>(new Set());    // "sold now" switches waiting for an answer
  const switchingRef = useRef<Set<number>>(new Set());
  /** The Sections window (owner, 2026-12-13: one place to add, rename or remove a section): where it grew from, or false when shut. */
  const [sectionsFrom, setSectionsFrom] = useState<DOMRect | null | false>(false);
  const [sectionForm, setSectionForm] = useState<{ id: number | null; name: LocalText; from: DOMRect | null } | null>(null);
  const [sectionProblem, setSectionProblem] = useState<string | null>(null);
  const [removing, setRemoving] = useState<({ kind: "product"; id: number; product: MenuProduct; from: DOMRect | null } | { kind: "section"; id: number; section: MenuSection; from: DOMRect | null }) | null>(null);
  const [removeProblem, setRemoveProblem] = useState<string | null>(null);
  // REQUEST KEY RULE: one key per "add" tap, kept in memory until it is saved, also when its window is reopened; "Try
  // again" sends the same one, so nothing is added twice.
  // A product or section changed sends no key and forgets none (2026-12-15). Why: "Saffron" is added, its reply lost; Rice's price
  // is changed, which cleared the key, and Saffron added again was on the menu twice
  const productKey = useRef<string | null>(null);
  const sectionKey = useRef<string | null>(null);

  // the menu's QR code (owner, 2026-12-11): the business's own page, which anyone may open without an account and order
  // from only once signed in (sql/RULES.md: LOOK BEFORE SIGNING IN). Its link comes from the login's business, so it never
  // waits for the menu; changes nothing, so it works in the view-only cloud copy of a hybrid business too.
  const { session } = useSession();
  const menuLink = session?.business.slug ? placeLink(session.business.slug) : null;
  const [qrFrom, setQrFrom] = useState<DOMRect | null | false>(false);   // false = closed; else where it grows from
  // the saved notes ("No onion"), waiters tap them on a dish and they print on the kitchen's ticket (moved here from Settings,
  // owner 2026-12-13: they belong to the menu); read when their window opens, added and removed in it (manage_menu)
  const [notesFrom, setNotesFrom] = useState<DOMRect | null | false>(false);
  const [notes, setNotes] = useState<SavedNote[] | null>(null);
  const [noteText, setNoteText] = useState("");
  const [noteBusy, setNoteBusy] = useState<number | "add" | null>(null);   // the note being removed, or "add": one tap = one request
  const noteBusyRef = useRef<number | "add" | null>(null);
  const setNoteBusyNow = useCallback((v: number | "add" | null) => { noteBusyRef.current = v; setNoteBusy(v); }, []);
  const notesAsked = useRef(0);
  const [noteError, setNoteError] = useState<string | null>(null);
  const loadNotes = useCallback(async () => {
    const n = ++notesAsked.current;
    try {
      const next = await withTimeout(db.settings.notes());
      if (n === notesAsked.current) { setNotes(next); setNoteError(null); }
    } catch (e) { if (n === notesAsked.current) setNoteError(errorKey(errorCode(e))); }
  }, [db]);
  const addNote = useCallback(async () => {
    const text = noteText.trim();
    if (!text) { setNoteError("error.NOTE_REQUIRED"); return; }
    if (noteBusyRef.current !== null) return;
    setNoteBusyNow("add"); setNoteError(null);
    try { await withTimeout(db.settings.addNote(text)); setNoteText(""); toast(t("toast.note_added", { note: text })); await loadNotes(); }
    catch (e) { setNoteError(errorKey(errorCode(e))); }   // the note stays in the field
    finally { setNoteBusyNow(null); }
  }, [noteText, db, toast, t, loadNotes, setNoteBusyNow]);
  const removeNote = useCallback(async (n: SavedNote) => {
    if (noteBusyRef.current !== null) return;
    setNoteBusyNow(n.id); setNoteError(null);
    try { await withTimeout(db.settings.removeNote(n.id)); toast(t("toast.note_removed", { note: n.text })); await loadNotes(); }
    catch (e) { const c = errorCode(e); setNoteError(errorKey(c)); if (c === "NOT_FOUND") void loadNotes(); }
    finally { setNoteBusyNow(null); }
  }, [db, toast, t, loadNotes, setNoteBusyNow]);
  const copyMenuLink = useCallback(async () => {
    if (!menuLink) return;
    try { await navigator.clipboard.writeText(menuLink); toast(t("toast.copied")); }
    catch { toast(t("toast.copy_failed")); }   // a plain http page (emergency mode) has no clipboard: the link stays on screen
  }, [menuLink, toast, t]);
  const downloadQr = useCallback(async () => {
    if (!menuLink || !session) return;
    try { saveFile(await qrPng(menuLink), `${session.business.slug}-menu-qr.png`); }
    catch { toast(t("toast.download_failed"), "danger"); }
  }, [menuLink, session, toast, t]);

  const load = useCallback(async (quiet = false) => {
    const n = ++sectionsAsked.current;
    if (!quiet) { setLoadError(null); setData(null); hasSections.current = false; }
    try {
      const next = await withTimeout(db.menu.sections());
      if (n !== sectionsAsked.current) return null;
      hasSections.current = true;
      setData(next);
      setLoadError(null);
      setSectionId((id) => (id !== null && next.sections.some((s) => s.id === id) ? id : null));   // All, as designed
      return next;
    } catch (e) {
      if (n === sectionsAsked.current && (!quiet || !hasSections.current)) setLoadError(errorKey(errorCode(e)));   // a failed quiet refresh keeps the menu on screen
      return null;
    }
  }, [db]);
  useEffect(() => { void load(); }, [load]);
  const sections = data?.sections ?? [];
  const section = sections.find((s) => s.id === sectionId) ?? null;
  useEffect(() => { const id = setTimeout(() => setSearch(query.trim()), 300); return () => clearTimeout(id); }, [query]);
  // the table's pages: searching looks in every section, as before
  const ask = useCallback((offset: number) => withTimeout(db.menu.list({ idMenu: search ? null : sectionId, search, sort: sort.by as MenuSort,
    descending: sort.descending, language, offset, onSale: sale === "all" ? null : sale === "on" })), [db, search, sectionId, sort, language, sale]);
  // the first 50, or (quiet, after a change) as many as the screen had; the rows stay until the new ones come
  const loadPage = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    // another section, search or sort: its placeholders until its own dishes come, never the old list (CLAUDE.md section 9)
    if (!quiet) { moreSeq.current++; setPageError(null); setMoreError(null); setLoadingMore(false); setPage(null); hasPage.current = false; }
    const had = page?.rows.length ?? 0;
    try {
      let p = await ask(0);
      const want = quiet ? Math.max(had, p.rows.length) : p.rows.length;
      while (p.rows.length < Math.min(want, p.total)) {
        const next = await ask(p.rows.length);
        if (next.rows.length === 0) break;
        p = joinPage(p.rows, next);
      }
      if (n === asked.current) { hasPage.current = true; setPage((prev) => (quiet ? keepJoined(p, prev?.rows ?? [], had) : p)); setPageError(null); }
      return p;
    } catch (e) { if (n === asked.current && (!quiet || !hasPage.current)) { setPage(null); setPageError(errorKey(errorCode(e))); } return null; }
  }, [ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new section, search, sort, language or filter starts again from the top
  useEffect(() => { void loadPage(); }, [ask]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;
    const m = ++moreSeq.current;
    setLoadingMore(true); setMoreError(null);
    try {
      const next = await ask(page.rows.length);
      if (n !== asked.current) return;
      setPage((p) => p && joinPage(p.rows, next));
    } catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { if (m === moreSeq.current) setLoadingMore(false); }
  }, [page, loadingMore, ask]);
  const products = useMemo(() => page?.rows ?? [], [page]);
  // the detail column: the product tapped, else the first one (large screen, tablet)
  const shown = products.find((p) => p.id === picked) ?? products[0] ?? null;
  const current = typeof editing === "number" ? products.find((p) => p.id === editing) ?? (editingSnap?.id === editing ? editingSnap : null) : null;
  const name = (n: LocalText) => pickText(n, language);

  const photos = usePhotos(t, shown?.id ?? null, shown ? name(shown.name) : "");

  const pickSection = useCallback((id: number | null) => { setSectionId(id); setQuery(""); setPicked(null); }, []);

  const openProduct = useCallback((p: MenuProduct) => {
    setEditing(p.id);
    setEditingSnap(p);
    setProblem(null);
    setForm({ idMenu: p.idMenu, name: { ...p.name }, description: { ...(p.description ?? {}) }, unit: p.unit, isPrepared: p.isPrepared, isActive: p.isActive,
      price: p.price === null ? "" : amountText(p.price), cost: p.cost === null ? "" : amountText(p.cost), barcode: p.barcode ?? "" });
  }, []);
  const newProduct = useCallback(() => {
    setEditing("new");
    setEditingSnap(null);
    setProblem(null);
    setForm(blank(sectionId ?? data?.sections[0]?.id ?? null));
  }, [sectionId, data]);
  const closeProduct = useCallback(() => { if (busyRef.current) return; setEditing(null); setEditingSnap(null); setProblem(null); }, []);
  const setField = useCallback(<K extends keyof ProductForm>(key: K, value: ProductForm[K]) => {
    setForm((f) => ({ ...f, [key]: value }));
    setProblem(null);
  }, []);
  const setName = useCallback((lang: keyof LocalText, value: string) => { setForm((f) => ({ ...f, name: { ...f.name, [lang]: value } })); setProblem(null); }, []);
  const setDescription = useCallback((lang: keyof LocalText, value: string) => { setForm((f) => ({ ...f, description: { ...f.description, [lang]: value } })); setProblem(null); }, []);

  // saves the form: the product, then its price, then its cost; a step that fails keeps everything typed, and "Save"
  // again finishes the rest (once addProduct succeeds, the form switches to that product so the next Save only finishes the rest)
  const save = useCallback(async () => {
    if (busyRef.current) return;
    const f = form;
    if (!hasName(f.name)) return setProblem("NAME_REQUIRED");
    if (f.idMenu === null) return setProblem("SECTION_REQUIRED");
    let price: number | null = null;
    if (f.price.trim()) {
      const r = checkAmount(f.price);
      if (!r.ok) return setProblem(r.code === "EMPTY" || r.code === "INVALID" ? "PRICE_INVALID" : r.code);
      price = r.value;
    }
    if (current?.price != null && price === null) return setProblem("PRICE_KEEP");
    let cost: number | null = null;
    if (f.isPrepared && f.cost.trim()) {
      const r = checkAmount(f.cost);
      if (!r.ok) return setProblem(r.code === "EMPTY" || r.code === "INVALID" ? "COST_INVALID" : r.code);
      cost = r.value;
    }
    setBusyNow(true);
    setProblem(null);
    try {
      const input = { idMenu: f.idMenu, name: f.name, unit: f.unit, isPrepared: f.isPrepared };
      let id: number;
      let base: Pick<MenuProduct, "price" | "cost" | "description" | "barcode"> | null = current;
      if (editing === "new") {
        productKey.current ??= newRequestKey();
        id = await withTimeout(db.menu.addProduct(productKey.current, { idMenu: input.idMenu, name: input.name, unit: input.unit }));
        if (editing === "new") productKey.current = null;
        // step 1 saved: move the form onto the created product right away so a failed step 2 never re-runs addProduct
        const created: MenuProduct = { id, idMenu: input.idMenu, name: { ...input.name }, description: null, unit: input.unit,
          isPrepared: input.isPrepared, isActive: true, price: null, cost: null, barcode: null, onSale: false, stock: 0, locked: false };
        setEditing(id); setEditingSnap(created); setPicked(id);
        base = created;
        if (!f.isActive) {
          await withTimeout(db.menu.updateProduct(id, { ...input, isActive: false }));
          setEditingSnap((s) => s && { ...s, isActive: false });
        }
      } else {
        id = editing as number;
        const was = current;
        const changed = !was || was.idMenu !== f.idMenu || was.unit !== f.unit || was.isPrepared !== f.isPrepared || was.isActive !== f.isActive
          || JSON.stringify(was.name) !== JSON.stringify(f.name);
        if (changed) {
          await withTimeout(db.menu.updateProduct(id, { ...input, isActive: f.isActive }));
          setEditingSnap((s) => s && { ...s, ...input, isActive: f.isActive });
        }
      }
      if (price !== null && price !== base?.price) {
        await withTimeout(db.menu.setPrice(id, price));
        setEditingSnap((s) => s && { ...s, price });
      }
      if (cost !== null && cost !== base?.cost) {
        await withTimeout(db.menu.setCost(id, cost));
        setEditingSnap((s) => s && { ...s, cost });
      }
      // the line under the name in the customer app: sent only when it changed; empty languages are left out, none clears it
      const description = cleanText(f.description);
      if (JSON.stringify(description) !== JSON.stringify(cleanText(base?.description ?? {}))) {
        await withTimeout(db.menu.setDescription(id, Object.keys(description).length ? description : null));
        setEditingSnap((s) => s && { ...s, description: Object.keys(description).length ? description : null });
      }
      // the code on its box (bought products only): sent only when it changed, so a wrong one saved from a paper is corrected
      const code = f.isPrepared ? "" : f.barcode.trim();
      if (code !== (base?.barcode ?? "")) {
        await withTimeout(db.menu.setBarcode(id, code || null));
        setEditingSnap((s) => s && { ...s, barcode: code || null });
      }
      toast(t(editing === "new" ? "toast.added" : "toast.saved", { name: name(f.name) }));
      // the form now shows what was saved, as the database holds it ("٦٠٠٠" typed reads back as 6000)
      void load(true);
      const saved = (await loadPage(true))?.rows.find((p) => p.id === id);
      if (saved) openProduct(saved); else setEditing(id);
      setPicked(id);
    } catch (e) {
      const code = errorCode(e);
      setProblem(code);
      if (code === "REQUEST_KEY_REUSED") productKey.current = null;   // REQUEST KEY RULE: the first try was saved; the next tap gets a new key
      void load(true); void loadPage(true);   // a lost reply or step 1 may have been saved: show the menu as it is now
    } finally {
      setBusyNow(false);
    }
  }, [form, current, editing, db, toast, t, load, loadPage, language, openProduct, setBusyNow]);   // name() reads language

  // the "sold now" switch in the list: one tap turns the product on or off at once (sold out for today)
  const toggleActive = useCallback(async (p: MenuProduct) => {
    if (switchingRef.current.has(p.id)) return;
    switchingRef.current.add(p.id);
    setSwitching(new Set(switchingRef.current));
    try {
      await withTimeout(db.menu.updateProduct(p.id, { idMenu: p.idMenu, name: p.name, unit: p.unit, isPrepared: p.isPrepared, isActive: !p.isActive }));
      setPage((d) => d && { ...d, rows: d.rows.map((x) => (x.id === p.id ? { ...x, isActive: !p.isActive, onSale: !p.isActive && x.reasons.length === 0 } : x)) });
      if (editing === p.id) {
        setForm((f) => ({ ...f, isActive: !p.isActive }));
        setEditingSnap((s) => s && { ...s, isActive: !p.isActive });
      }
      toast(t(p.isActive ? "toast.sold_out" : "toast.on_sale", { name: name(p.name) }));
      if (sale !== "all") await loadPage(true);
    } catch (e) {
      toast(t(errorKey(errorCode(e))), "danger");
    } finally {
      switchingRef.current.delete(p.id);
      setSwitching(new Set(switchingRef.current));
    }
  }, [db, editing, toast, t, language, sale, loadPage]);   // name() reads language

  const openSection = useCallback((s: MenuSection | null, from: DOMRect | null) => {
    setSectionProblem(null);
    setSectionForm({ id: s?.id ?? null, name: s ? { ...s.name } : {}, from });
  }, []);
  const setSectionName = useCallback((lang: keyof LocalText, value: string) => {
    setSectionForm((f) => f && { ...f, name: { ...f.name, [lang]: value } });
    setSectionProblem(null);
  }, []);
  const saveSection = useCallback(async () => {
    const f = sectionForm;
    if (!f || busyRef.current) return;
    if (!hasName(f.name)) return setSectionProblem("NAME_REQUIRED");
    setBusyNow(true);
    setSectionProblem(null);
    try {
      let id = f.id;
      if (id === null) {
        sectionKey.current ??= newRequestKey();
        id = await withTimeout(db.menu.addSection(sectionKey.current, f.name));
      } else {
        await withTimeout(db.menu.renameSection(id, f.name));
      }
      if (f.id === null) sectionKey.current = null;
      toast(t(f.id === null ? "toast.section_added" : "toast.saved", { name: name(f.name) }));
      setSectionForm(null);
      await load(true);
      if (f.id !== null) void loadPage(true);
      setSectionId(id);
      setQuery("");
    } catch (e) {
      const code = errorCode(e);
      setSectionProblem(code);
      if (code === "REQUEST_KEY_REUSED") sectionKey.current = null;   // REQUEST KEY RULE: the first try was saved; the next tap gets a new key
      void load(true);   // a lost reply may have been saved, or it was removed on another device: show the menu as it is now
    } finally {
      setBusyNow(false);
    }
  }, [sectionForm, db, toast, t, load, language, setBusyNow]);   // name() reads language

  const askRemove = useCallback((kind: "product" | "section", id: number, from: DOMRect | null) => {
    setRemoveProblem(null);
    if (kind === "product") {
      const product = products.find((p) => p.id === id) ?? (editingSnap?.id === id ? editingSnap : null);
      if (!product) return;
      setRemoving({ kind, id, product, from });
    } else {
      const sec = data?.sections.find((s) => s.id === id) ?? null;
      if (!sec) return;
      setRemoving({ kind, id, section: sec, from });
    }
  }, [products, editingSnap, data]);
  const removingName = removing ? name(removing.kind === "product" ? removing.product.name : removing.section.name) : "";
  const confirmRemove = useCallback(async () => {
    const r = removing;
    if (!r || busyRef.current) return;
    setBusyNow(true);
    setRemoveProblem(null);
    try {
      if (r.kind === "product") {
        await withTimeout(db.menu.removeProduct(r.product));
        if (editing === r.id) { setEditing(null); setEditingSnap(null); }
      } else {
        await withTimeout(db.menu.removeSection(r.section));
        setSectionForm(null);
      }
      toast(t("toast.removed", { name: removingName }));
      setRemoving(null);
      if (r.kind === "section") { setSectionId(null); await load(true); } else { void load(true); await loadPage(true); }
    } catch (e) {
      const code = errorCode(e);
      setRemoveProblem(code);
      if (code === "NOT_FOUND") { void load(true); void loadPage(true); }   // removed on another device: show the menu as it is now
    } finally {
      setBusyNow(false);
    }
  }, [removing, db, editing, toast, t, removingName, load, loadPage, setBusyNow]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); void loadPage(true); void photos.reload(); });
  return {
    loading: data === null && loadError === null, loadError, retry: () => void load(),
    currency: data?.currency ?? { code: "IQD" }, sections, section, pickSection, query, setQuery, products, sale, setSale,
    tableLoading: page === null && pageError === null, pageError, retryPage: () => void loadPage(), costsSeen: page?.costsSeen ?? false,
    sort, setSort, shown, pick: setPicked, picked,
    paging: { loaded: products.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    editing, current, form, setField, setName, setDescription, openProduct, newProduct, closeProduct, save, busy, problem,
    switching, toggleActive,
    sectionsOpen: sectionsFrom !== false, sectionsFrom: sectionsFrom || null, openSections: (from: DOMRect | null) => setSectionsFrom(from),
    closeSections: () => { if (!busyRef.current) setSectionsFrom(false); },
    sectionForm, openSection, setSectionName, saveSection, closeSection: () => { if (!busyRef.current) setSectionForm(null); }, sectionProblem,
    removing, removingName, askRemove, confirmRemove, cancelRemove: () => { if (!busyRef.current) setRemoving(null); }, removeProblem, name, photos,
    notesOpen: notesFrom !== false, notesFrom: notesFrom || null, notes, noteText, noteBusy, noteError,
    openNotes: (from: DOMRect | null) => { setNotesFrom(from); setNoteText(""); setNoteError(null); setNotes(null); void loadNotes(); },
    closeNotes: () => { if (noteBusyRef.current === null) setNotesFrom(false); }, retryNotes: () => { setNoteError(null); void loadNotes(); },
    setNoteText: (v: string) => { setNoteText(v); setNoteError(null); }, addNote, removeNote,
    menuLink, qrOpen: qrFrom !== false, qrFrom: qrFrom || null, openQr: (from: DOMRect | null) => setQrFrom(from), closeQr: () => setQrFrom(false),
    copyMenuLink, downloadQr,
  };
}
export type MenuState = ReturnType<typeof useMenu>;
