// apps/staff/app/(shared)/suppliers/supplier/supplier.paper.ts — the supplier's paper being typed in the New invoice and
// Receive stock windows (owner, 2026-12-14: "the entire thing all in one modal"): its lines, each a product already kept in
// stock or a new one (name, menu section, unit), how many, the total on the paper, the expiry and the barcode on the box;
// the search that finds a product by its name or its barcode; and what a scan does (the camera or a scanner gun, which types
// the code and Enter): a known code adds its product, an unknown one waits for the product it belongs to, a line's own scan
// gives it its code. Saved whole by create_invoice_with_stock or receive_stock_lines (INVOICE LINES RULE). No JSX.
"use client";
import { useCallback, useMemo, useRef, useState } from "react";
import type { InvoiceLine, StockProduct } from "@fasolya/services/suppliers";
import type { MenuSection, Unit } from "@fasolya/services/menu";
import { pickText } from "@fasolya/services/text";
import { checkAmount, checkQuantity, parseAmount, type Language } from "@fasolya/ui/i18n";

/** One line of the paper as it is typed: `idProduct` null is a new product (its name, section and unit). `savedCode`: the
 *  barcode the product already has, which a paper never replaces (PRODUCT_HAS_BARCODE). */
export type PaperLine = {
  key: number; idProduct: number | null; name: string; idMenu: number | null; unit: Unit;
  quantity: string; total: string; expiry: string; barcode: string; savedCode: string | null;
};
/** Where the next scan goes: "add" (find or add its product) or a line's key (that line's barcode). */
export type ScanTarget = "add" | number;
// UNIT RULE (owner, 2026-12-16): piece, kilo, litre only; the database refuses the rest (0366)
export const UNITS: Unit[] = ["piece", "kg", "l"];

// the codes the database takes (product_barcode_format), so a wrong one is said before it is sent
export const goodCode = (c: string) => /^[0-9A-Za-z._-]{3,64}$/.test(c);
/** The camera's reads, one picture at a time: a code is taken only once two pictures in a row read the same one (owner,
 *  2026-12-20). Why: one blurry picture can misread a label with no check digit (Code 39, ITF, Codabar), and a wrong code
 *  saved on a product makes every later scan of the real label find nothing. A picture with no code changes nothing; a
 *  different code starts again. */
export function twoReads() {
  let last: string | null = null;
  return (code: string | null | undefined): string | null => {
    if (!code) return null;
    if (code === last) return code;
    last = code;
    return null;
  };
}
/** A real calendar day the database takes (2000 to 2199: invoice_due_date_range, fn_product_finish_expiry_range). */
export const goodDay = (d: string) => {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(d) || d < "2000-01-01" || d > "2199-12-31") return false;
  const t = Date.parse(`${d}T00:00:00Z`);
  return !Number.isNaN(t) && new Date(t).toISOString().slice(0, 10) === d;
};
/** What scanning or typing a code into the search means: only a code-looking text with no product name matching it.
 *  Why: a scanner gun types the code into the search, and "Rice" must still search rice. */
const looksLikeCode = (text: string) => /^[0-9A-Za-z._-]{6,64}$/.test(text) && /\d/.test(text);

/** The lines in the shape the service sends, or the first line's problem: its key and the code the window says. */
export function linesToSend(lines: PaperLine[], language: Language): { lines: InvoiceLine[] } | { key: number | null; code: string } {
  if (!lines.length) return { key: null, code: "LINES_REQUIRED" };
  const out: InvoiceLine[] = [];
  const codes = new Map<string, string>();   // a code given to two different products on one paper
  for (const l of lines) {
    if (l.idProduct === null && !l.name.trim()) return { key: l.key, code: "PRODUCT_NAME_REQUIRED" };
    if (l.idProduct === null && l.idMenu === null) return { key: l.key, code: "SECTION_REQUIRED" };
    const qr = checkQuantity(l.quantity);
    if (!qr.ok) return { key: l.key, code: qr.code === "EMPTY" || qr.code === "INVALID" ? "QUANTITY_REQUIRED" : qr.code };
    const quantity = qr.value;
    const tr = checkAmount(l.total);
    if (!tr.ok) return { key: l.key, code: tr.code === "EMPTY" || tr.code === "INVALID" ? "AMOUNT_REQUIRED" : tr.code };
    const total = tr.value;
    if (l.expiry && !goodDay(l.expiry)) return { key: l.key, code: "EXPIRY_INVALID" };
    const code = l.barcode.trim();
    if (code && !goodCode(code)) return { key: l.key, code: "BARCODE_INVALID" };
    if (code) {
      // the same new product on two lines (its name, section and unit) is one product, as the database saves it (0374)
      const product = l.idProduct !== null ? `id ${l.idProduct}` : `new ${l.idMenu} ${l.unit} ${l.name.trim().toLowerCase()}`;
      if (codes.has(code) && codes.get(code) !== product) return { key: l.key, code: "BARCODE_TAKEN" };
      codes.set(code, product);
    }
    out.push({
      product: l.idProduct !== null ? { id: l.idProduct } : { name: { [language]: l.name.trim() }, idMenu: l.idMenu!, unit: l.unit },
      quantity, total, expiry: l.expiry || null,
      // a product's own code is never sent again: it is already saved on the product
      barcode: code && code !== l.savedCode ? code : null,
    });
  }
  return { lines: out };
}

/** The paper's state and actions. `say` shows a problem at the window's foot (null clears it). */
export function usePaper(products: StockProduct[] | null, sections: MenuSection[] | null, language: Language, say: (code: string | null) => void) {
  const [lines, setLines] = useState<PaperLine[]>([]);
  const [search, setSearchNow] = useState("");
  const [pending, setPending] = useState<string | null>(null);   // a scanned code no product has yet, waiting for its product
  const [scan, setScan] = useState<ScanTarget | null>(null);      // the camera is open, and for what
  const [badLine, setBadLine] = useState<number | null>(null);    // the line the last problem is on, marked red
  const lastSection = useRef<number | null>(null);                // a new product's section: the last one chosen on this device's window
  const next = useRef(1);

  const reset = useCallback(() => { setLines([]); setSearchNow(""); setPending(null); setScan(null); setBadLine(null); }, []);
  const byCode = useCallback((code: string) => (products ?? []).find((p) => p.barcode === code) ?? null, [products]);

  const matches = useMemo(() => {
    const q = search.trim().toLowerCase();
    if (!q) return [];
    return (products ?? []).filter((p) => pickText(p.name, language).toLowerCase().includes(q) || (p.barcode ?? "").toLowerCase().includes(q)).slice(0, 8);
  }, [products, search, language]);

  /** Adds a line for a product kept in stock; a code waiting for its product goes on it. */
  const addKnown = useCallback((p: StockProduct, code: string | null = pending) => {
    if (code && p.barcode && p.barcode !== code) { say("PRODUCT_HAS_BARCODE"); return; }
    const key = next.current++;
    setLines((ls) => [...ls, { key, idProduct: p.id, name: "", idMenu: null, unit: p.unit, quantity: "", total: "", expiry: "",
      barcode: p.barcode ?? code ?? "", savedCode: p.barcode }]);
    setSearchNow(""); setPending(null); setBadLine(null); say(null);
  }, [pending, say]);
  /** Adds a line for a new product, named from the search (unless it was a code), with the code waiting for it. */
  const addNew = useCallback(() => {
    const typed = search.trim();
    const code = pending ?? (looksLikeCode(typed) && !byCode(typed) ? typed : null);
    const key = next.current++;
    const keptSection = lastSection.current !== null && sections?.some((s) => s.id === lastSection.current) ? lastSection.current : null;
    setLines((ls) => [...ls, { key, idProduct: null, name: code === typed ? "" : typed, idMenu: keptSection ?? sections?.[0]?.id ?? null,
      unit: "piece", quantity: "", total: "", expiry: "", barcode: code ?? "", savedCode: null }]);
    setSearchNow(""); setPending(null); setBadLine(null); say(null);
  }, [search, pending, byCode, sections, say]);

  /** A code read by the camera, or typed by a scanner gun. */
  const scanned = useCallback((raw: string, target: ScanTarget = "add") => {
    const code = raw.trim();
    setScan(null);
    if (!goodCode(code)) { say("BARCODE_INVALID"); return; }
    const owner = byCode(code);
    if (target !== "add") {
      // the line's own code: refused when another product has it, or the line's product has another
      const line = lines.find((l) => l.key === target);
      if (!line) return;
      if (owner && owner.id !== line.idProduct) { setBadLine(line.key); say("BARCODE_TAKEN"); return; }
      if (line.savedCode && line.savedCode !== code) { setBadLine(line.key); say("PRODUCT_HAS_BARCODE"); return; }
      setLines((ls) => ls.map((l) => (l.key === target ? { ...l, barcode: code } : l))); setBadLine(null); say(null);
      return;
    }
    if (owner) { addKnown(owner, null); return; }
    // a code no product has: it waits until its product is tapped, or a new product is added
    setPending(code); setSearchNow(""); say(null);
  }, [byCode, lines, addKnown, say]);

  /** Enter in the search: a scanner gun's code, else the first product found. */
  const enter = useCallback(() => {
    const typed = search.trim();
    if (!typed) return;
    if (byCode(typed) || (looksLikeCode(typed) && matches.length === 0)) { scanned(typed); return; }
    if (matches[0]) addKnown(matches[0]);
  }, [search, byCode, matches, scanned, addKnown]);

  const setLine = useCallback(<K extends keyof PaperLine>(key: number, k: K, v: PaperLine[K]) => {
    if (k === "idMenu") lastSection.current = v as number;
    setLines((ls) => ls.map((l) => (l.key === key ? { ...l, [k]: v } : l))); setBadLine(null); say(null);
  }, [say]);
  const removeLine = useCallback((key: number) => { setLines((ls) => ls.filter((l) => l.key !== key)); setBadLine(null); say(null); }, [say]);
  // the paper's total so far, from the lines typed (the database adds it again when it saves)
  const sum = useMemo(() => lines.reduce((a, l) => a + (parseAmount(l.total) ?? 0), 0), [lines]);

  return {
    lines, search, setSearch: (v: string) => { setSearchNow(v); say(null); }, matches, pending, clearPending: () => setPending(null),
    scan, openScan: (target: ScanTarget) => { setScan(target); say(null); }, closeScan: () => setScan(null), scanned, enter,
    addKnown, addNew, setLine, removeLine, sum, badLine, setBadLine, reset,
  };
}
export type Paper = ReturnType<typeof usePaper>;
