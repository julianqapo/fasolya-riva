// apps/staff/app/(shared)/menu/menu.logic.ts — the Menu page's state and actions: the sections and products, which
// section and product are open, the product form (name in the four languages, section, unit, kitchen or stock, price,
// cost, sold now), the section window, removing, and the quick "sold now" switch in the list. Data only through
// useServices() (CLAUDE.md section 5). No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { MenuData, MenuProduct, MenuSection, Unit } from "@fasolya/services/menu";
import { pickText, type LocalText } from "@fasolya/services/text";
import { amountText, parseAmount, type Language } from "@fasolya/ui/i18n";
import { useToast } from "@fasolya/ui/components/Toast";
import { useStored } from "@fasolya/ui/stored";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (its i18n or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["NAME_REQUIRED", "SECTION_REQUIRED", "SECTION_NOT_EMPTY", "SECTION_REMOVED", "PRICE_INVALID", "COST_INVALID", "PRICE_KEEP", "PRODUCT_LOCKED",
  "NOT_FOUND", "NEGATIVE_VALUE", "INVALID_VALUE", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** What the product form holds while the person types: amounts as typed text, so nothing typed is ever lost. */
export type ProductForm = { idMenu: number | null; name: LocalText; unit: Unit; isPrepared: boolean; isActive: boolean; price: string; cost: string };

const blank = (idMenu: number | null): ProductForm =>
  ({ idMenu, name: {}, unit: "portion", isPrepared: true, isActive: true, price: "", cost: "" });
const hasName = (n: LocalText) => Object.values(n).some((v) => v?.trim());

export function useMenu(t: T, language: Language) {
  const { db } = useServices();
  const toast = useToast();
  const [data, setData] = useState<MenuData | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [sectionId, setSectionId] = useState<number | null>(null);
  const [query, setQuery] = useState("");
  const [editing, setEditing] = useState<number | "new" | null>(null);   // the product open in the form
  const [form, setForm] = useState<ProductForm>(blank(null));
  const [busy, setBusy] = useState(false);                                // one tap = one request
  const [problem, setProblem] = useState<string | null>(null);
  const [switching, setSwitching] = useState<Set<number>>(new Set());    // "sold now" switches waiting for an answer
  const [sectionForm, setSectionForm] = useState<{ id: number | null; name: LocalText; from: DOMRect | null } | null>(null);
  const [sectionProblem, setSectionProblem] = useState<string | null>(null);
  const [removing, setRemoving] = useState<{ kind: "product" | "section"; id: number; from: DOMRect | null } | null>(null);
  const [removeProblem, setRemoveProblem] = useState<string | null>(null);
  // REQUEST KEY RULE: one key per "add" tap, kept in memory; "Try again" sends the same one, so nothing is added twice
  const productKey = useRef<string | null>(null);
  // the form's part (Panel "menu/editor"): opening a product or adding one opens it if it was folded, or the tap would
  // seem to do nothing
  const [, setEditorPart] = useStored("fasolya:panel:menu/editor", "open");
  const sectionKey = useRef<string | null>(null);

  const load = useCallback(async (quiet = false) => {
    if (!quiet) { setLoadError(null); setData(null); }
    try {
      const next = await withTimeout(db.menu.load());
      setData(next);
      setLoadError(null);
      setSectionId((id) => (id !== null && next.sections.some((s) => s.id === id) ? id : next.sections[0]?.id ?? null));
      return next;
    } catch (e) {
      if (!quiet) setLoadError(errorKey(errorCode(e)));   // a failed quiet refresh keeps the menu on screen
      return null;
    }
  }, [db]);
  useEffect(() => { void load(); }, [load]);

  const sections = useMemo(() => (data?.sections ?? []).map((s) => ({
    ...s, count: (data?.products ?? []).filter((p) => p.idMenu === s.id).length,
  })), [data]);
  const section = sections.find((s) => s.id === sectionId) ?? null;
  // searching looks in every section; otherwise the open section's products
  const products = useMemo(() => {
    const all = data?.products ?? [];
    const q = query.trim().toLowerCase();
    if (q) return all.filter((p) => Object.values(p.name).some((n) => n?.toLowerCase().includes(q)));
    return all.filter((p) => p.idMenu === sectionId);
  }, [data, query, sectionId]);
  const current = typeof editing === "number" ? data?.products.find((p) => p.id === editing) ?? null : null;
  const name = (n: LocalText) => pickText(n, language);
  const decimals = data?.currency.decimals ?? 0;

  const pickSection = useCallback((id: number) => { setSectionId(id); setQuery(""); }, []);

  const openProduct = useCallback((p: MenuProduct) => {
    setEditorPart("open");
    setEditing(p.id);
    setProblem(null);
    setForm({ idMenu: p.idMenu, name: { ...p.name }, unit: p.unit, isPrepared: p.isPrepared, isActive: p.isActive,
      price: p.price === null ? "" : amountText(p.price, decimals), cost: p.cost === null ? "" : amountText(p.cost, decimals) });
  }, [decimals, setEditorPart]);
  const newProduct = useCallback(() => {
    setEditorPart("open");
    setEditing("new");
    setProblem(null);
    productKey.current = null;
    setForm(blank(sectionId ?? data?.sections[0]?.id ?? null));
  }, [sectionId, data, setEditorPart]);
  const closeProduct = useCallback(() => { setEditing(null); setProblem(null); }, []);
  const setField = useCallback(<K extends keyof ProductForm>(key: K, value: ProductForm[K]) => {
    setForm((f) => ({ ...f, [key]: value }));
    setProblem(null);
  }, []);
  const setName = useCallback((lang: keyof LocalText, value: string) => setForm((f) => ({ ...f, name: { ...f.name, [lang]: value } })), []);

  // saves the form: the product, then its price, then its cost; a step that fails keeps everything typed, and "Save"
  // again finishes the rest (the add itself is not repeated: its request key)
  const save = useCallback(async () => {
    const f = form;
    if (!hasName(f.name)) return setProblem("NAME_REQUIRED");
    if (f.idMenu === null) return setProblem("SECTION_REQUIRED");
    const price = f.price.trim() ? parseAmount(f.price, decimals) : null;
    if (f.price.trim() && price === null) return setProblem("PRICE_INVALID");
    if (current?.price != null && price === null) return setProblem("PRICE_KEEP");
    const cost = f.isPrepared && f.cost.trim() ? parseAmount(f.cost, decimals) : null;
    if (f.isPrepared && f.cost.trim() && cost === null) return setProblem("COST_INVALID");
    setBusy(true);
    setProblem(null);
    try {
      const input = { idMenu: f.idMenu, name: f.name, unit: f.unit, isPrepared: f.isPrepared };
      let id: number;
      if (editing === "new") {
        productKey.current ??= crypto.randomUUID();
        id = await withTimeout(db.menu.addProduct(productKey.current, input));
        if (!f.isActive) await withTimeout(db.menu.updateProduct(id, { ...input, isActive: false }));
      } else {
        id = editing as number;
        const was = current!;
        const changed = was.idMenu !== f.idMenu || was.unit !== f.unit || was.isPrepared !== f.isPrepared || was.isActive !== f.isActive
          || JSON.stringify(was.name) !== JSON.stringify(f.name);
        if (changed) await withTimeout(db.menu.updateProduct(id, { ...input, isActive: f.isActive }));
      }
      if (price !== null && price !== (editing === "new" ? null : current?.price)) await withTimeout(db.menu.setPrice(id, price));
      if (cost !== null && cost !== (editing === "new" ? null : current?.cost)) await withTimeout(db.menu.setCost(id, cost));
      productKey.current = null;
      toast(t(editing === "new" ? "toast.added" : "toast.saved", { name: name(f.name) }));
      // the form now shows what was saved, as the database holds it ("٦٠٠٠" typed reads back as 6000)
      const saved = (await load(true))?.products.find((p) => p.id === id);
      if (saved) openProduct(saved); else setEditing(id);
      setSectionId(f.idMenu);
    } catch (e) {
      const code = errorCode(e);
      setProblem(code);
      if (code === "NOT_FOUND") void load(true);   // removed on another device: show the menu as it is now
    } finally {
      setBusy(false);
    }
  }, [form, decimals, current, editing, db, toast, t, load, language, openProduct]);   // name() reads language

  // the "sold now" switch in the list: one tap turns the product on or off at once (sold out for today)
  const toggleActive = useCallback(async (p: MenuProduct) => {
    setSwitching((s) => new Set(s).add(p.id));
    try {
      await withTimeout(db.menu.updateProduct(p.id, { idMenu: p.idMenu, name: p.name, unit: p.unit, isPrepared: p.isPrepared, isActive: !p.isActive }));
      setData((d) => d && { ...d, products: d.products.map((x) => (x.id === p.id ? { ...x, isActive: !p.isActive } : x)) });
      if (editing === p.id) setForm((f) => ({ ...f, isActive: !p.isActive }));
      toast(t(p.isActive ? "toast.sold_out" : "toast.on_sale", { name: name(p.name) }));
    } catch (e) {
      toast(t(errorKey(errorCode(e))), "danger");
    } finally {
      setSwitching((s) => { const n = new Set(s); n.delete(p.id); return n; });
    }
  }, [db, editing, toast, t, language]);   // name() reads language

  const openSection = useCallback((s: MenuSection | null, from: DOMRect | null) => {
    sectionKey.current = null;
    setSectionProblem(null);
    setSectionForm({ id: s?.id ?? null, name: s ? { ...s.name } : {}, from });
  }, []);
  const setSectionName = useCallback((lang: keyof LocalText, value: string) => {
    setSectionForm((f) => f && { ...f, name: { ...f.name, [lang]: value } });
    setSectionProblem(null);
  }, []);
  const saveSection = useCallback(async () => {
    const f = sectionForm;
    if (!f) return;
    if (!hasName(f.name)) return setSectionProblem("NAME_REQUIRED");
    setBusy(true);
    setSectionProblem(null);
    try {
      let id = f.id;
      if (id === null) {
        sectionKey.current ??= crypto.randomUUID();
        id = await withTimeout(db.menu.addSection(sectionKey.current, f.name));
      } else {
        await withTimeout(db.menu.renameSection(id, f.name));
      }
      sectionKey.current = null;
      toast(t(f.id === null ? "toast.section_added" : "toast.saved", { name: name(f.name) }));
      setSectionForm(null);
      await load(true);
      setSectionId(id);
      setQuery("");
    } catch (e) {
      const code = errorCode(e);
      setSectionProblem(code);
      if (code === "NOT_FOUND") void load(true);   // removed on another device: show the menu as it is now
    } finally {
      setBusy(false);
    }
  }, [sectionForm, db, toast, t, load, language]);   // name() reads language

  const askRemove = useCallback((kind: "product" | "section", id: number, from: DOMRect | null) => {
    setRemoveProblem(null);
    setRemoving({ kind, id, from });
  }, []);
  const removingName = removing
    ? name((removing.kind === "product" ? data?.products : data?.sections)?.find((x) => x.id === removing.id)?.name ?? {}) : "";
  const confirmRemove = useCallback(async () => {
    const r = removing;
    if (!r || !data) return;
    setBusy(true);
    setRemoveProblem(null);
    try {
      if (r.kind === "product") {
        await withTimeout(db.menu.removeProduct(data.products.find((p) => p.id === r.id)!));
        if (editing === r.id) setEditing(null);
      } else {
        await withTimeout(db.menu.removeSection(data.sections.find((s) => s.id === r.id)!));
        setSectionForm(null);
      }
      toast(t("toast.removed", { name: removingName }));
      setRemoving(null);
      await load(true);
    } catch (e) {
      const code = errorCode(e);
      setRemoveProblem(code);
      if (code === "NOT_FOUND") void load(true);   // removed on another device: show the menu as it is now
    } finally {
      setBusy(false);
    }
  }, [removing, data, db, editing, toast, t, removingName, load]);

  return {
    loading: data === null && loadError === null, loadError, retry: () => void load(),
    currency: data?.currency ?? { code: "IQD", decimals: 0 }, sections, section, pickSection, query, setQuery, products,
    editing, current, form, setField, setName, openProduct, newProduct, closeProduct, save, busy, problem,
    switching, toggleActive,
    sectionForm, openSection, setSectionName, saveSection, closeSection: () => setSectionForm(null), sectionProblem,
    removing, removingName, askRemove, confirmRemove, cancelRemove: () => setRemoving(null), removeProblem, name,
  };
}
export type MenuState = ReturnType<typeof useMenu>;
