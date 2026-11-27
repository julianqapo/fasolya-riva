// apps/staff/app/(shared)/suppliers/suppliers.sections.tsx — the Suppliers page's parts, the same in every layout; each
// view arranges them: the filter tiles on the header band, the suppliers, the picked supplier's invoices, and the
// picked invoice with the stock received and the money paid. Every change opens a window (suppliers.windows.tsx).
// Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { ArrowLeft, ArrowRight, BadgePercent, Ban, CircleCheck, FilePlus2, FileText, HandCoins, Mail, PackagePlus, Pencil, Search, Store, Truck,
  TriangleAlert, Undo2 } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatDateTime, formatMoney, formatNumber, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import { pickText } from "@fasolya/services/text";
import { invoiceLeft } from "@fasolya/services/suppliers";
import type { SuppliersState } from "./suppliers.logic.ts";
import styles from "./suppliers.module.css";

export type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: SuppliersState; touch: boolean };
export const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, c.decimals, language) : "");
// shortcut: dates in the device's time zone (the session does not carry the business's yet); upgrade when it does
export const day = (d: Date, language: Language) => formatDateTime(d, language, Intl.DateTimeFormat().resolvedOptions().timeZone, { dateStyle: "medium" });

/** All and Owed money on the header band, each with its count. */
export function FilterStrip({ t, language, s }: Omit<P, "touch">) {
  const tiles = (["all", "due"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="suppliers-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

function Failed({ t, text, retry, touch }: { t: T; text: string; retry: () => void; touch: boolean }) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(text)}</p>
    <Button touch={touch} data-help="retry" onClick={retry}>{t("retry")}</Button></div>;
}

/** The suppliers, those owed money first, with a search. */
export function SupplierList({ t, language, s, touch }: P) {
  if (s.loadError) return <Failed t={t} text={s.loadError} retry={s.retry} touch={touch} />;
  return (
    <div className={styles.list}>
      <label className={styles.search}><Icon icon={Search} size={18} />
        <Input label={t("search")} touch={touch} value={s.search} onChange={(e) => s.setSearch(e.target.value)} /></label>
      {s.loading && [0, 1, 2].map((i) => <Skeleton key={i} height={64} radius={18} />)}
      {!s.loading && s.shown.length === 0 && <div className={styles.empty}><Icon icon={Truck} /><p>{t(s.search ? "empty.search" : `empty.${s.filter}`)}</p></div>}
      <AnimatePresence mode="popLayout" initial={false}>
        {s.shown.map((x, i) => (
          <ListRow key={x.id} index={i}>
            <button type="button" className={`${styles.row} ${s.picked === x.id ? styles.rowOn : ""} ${x.isActive ? "" : styles.off}`}
              data-help="supplier" aria-pressed={s.picked === x.id} onClick={() => s.pick(x.id)}>
              <span className={styles.avatar}><Icon icon={Store} size={20} /></span>
              <span className={styles.rowText}>
                <span className={styles.name}>{x.name}</span>
                <span className={styles.meta}>{x.isActive ? (x.email ?? t("no_email")) : t("inactive")}</span>
              </span>
              {x.due > 0 ? <span className={`numeric ${styles.due}`}>{money(x.due, s.base, language)}</span>
                : <span className={styles.clear}><Icon icon={CircleCheck} size={16} />{t("nothing_due")}</span>}
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

export function AddSupplier({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <Button variant="primary" touch={touch} className={styles.grow} data-help="supplier-add"
    onClick={(e) => s.open({ kind: "supplier", supplier: null }, e.currentTarget.getBoundingClientRect())}><Icon icon={Truck} />{t("add_supplier")}</Button>;
}

/** The picked supplier (Edit) and their invoices, newest first. */
export function InvoiceList({ t, language, s, touch }: P) {
  const c = s.current;
  if (!c) return <div className={styles.empty}><Icon icon={Truck} /><p>{t("pick_supplier")}</p></div>;
  return (
    <div className={styles.list}>
      <div className={styles.head}>
        <span className={styles.rowText}>
          <span className={styles.bigName}>{c.name}</span>
          <span className={styles.meta}><Icon icon={Mail} size={14} /><span dir="ltr">{c.email ?? t("no_email")}</span></span>
        </span>
        <Button touch={touch} data-help="supplier-edit" onClick={(e) => s.open({ kind: "supplier", supplier: c }, e.currentTarget.getBoundingClientRect())}>
          <Icon icon={Pencil} />{t("edit")}</Button>
      </div>
      <div className={styles.total}><span>{t("due_total")}</span><strong className="numeric">{money(c.due, s.base, language)}</strong></div>
      {s.partError && s.invoices === null && <Failed t={t} text={s.partError} retry={s.retryPart} touch={touch} />}
      {!s.partError && s.invoices === null && [0, 1].map((i) => <Skeleton key={i} height={64} radius={18} />)}
      {s.invoices?.length === 0 && <div className={styles.empty}><Icon icon={FileText} /><p>{t("empty.invoices")}</p></div>}
      <AnimatePresence mode="popLayout" initial={false}>
        {s.invoices?.map((x, i) => {
          const left = invoiceLeft(x);
          return (
            <ListRow key={x.id} index={i}>
              <button type="button" className={`${styles.row} ${s.pickedInvoice === x.id ? styles.rowOn : ""}`} data-help="invoice"
                aria-pressed={s.pickedInvoice === x.id} onClick={() => s.pickInvoice(x.id)}>
                <span className={styles.docIcon}><Icon icon={FileText} size={18} /></span>
                <span className={styles.rowText}>
                  <span className={styles.name}>{t("invoice", { n: formatNumber(x.number, language) })}</span>
                  <span className={styles.meta}>{day(x.createdAt, language)} · {money(x.finalTotal, x.currency, language)}</span>
                </span>
                {left > 0 ? <span className={`numeric ${styles.due}`}>{money(left, x.currency, language)}</span>
                  : <span className={styles.clear}><Icon icon={CircleCheck} size={16} />{t("paid")}</span>}
              </button>
            </ListRow>
          );
        })}
      </AnimatePresence>
    </div>
  );
}

export function NewInvoice({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <Button touch={touch} className={styles.grow} data-help="invoice-add" disabled={!s.current || !s.current.isActive}
    onClick={(e) => s.open({ kind: "invoice" }, e.currentTarget.getBoundingClientRect())}><Icon icon={FilePlus2} />{t("new_invoice")}</Button>;
}

/** The picked invoice: its totals, the stock received on it, and the money paid. */
export function InvoiceDetail({ t, language, s, touch }: P) {
  if (!s.pickedInvoice) return <div className={styles.empty}><Icon icon={FileText} /><p>{t("pick_invoice")}</p></div>;
  if (s.partError && !s.detail) return <Failed t={t} text={s.partError} retry={s.retryPart} touch={touch} />;
  const d = s.detail;
  if (!d) return <div className={styles.list}>{[0, 1, 2].map((i) => <Skeleton key={i} height={64} radius={18} />)}</div>;
  const c = d.invoice.currency;
  const fact = (label: string, value: number, tone = "") => (
    <div className={`${styles.fact} ${tone}`}><span>{label}</span><strong className="numeric">{money(value, c, language)}</strong></div>);
  return (
    <div className={styles.list}>
      <div className={styles.facts}>
        {fact(t("total"), d.invoice.finalTotal)}
        {fact(t("paid_so_far"), d.invoice.paid)}
        {fact(t("left"), s.left, s.left > 0 ? styles.factDue : styles.factDone)}
      </div>
      <h3 className={styles.sub}>{t("stock_received")}</h3>
      {d.batches.length === 0 && <p className={styles.hint}>{t("empty.batches")}</p>}
      <AnimatePresence mode="popLayout" initial={false}>
        {d.batches.map((b, i) => (
          <ListRow key={b.id} index={i}>
            <div className={styles.item}>
              <span className={`numeric ${styles.qty}`}>{formatNumber(b.quantity, language, Number.isInteger(b.quantity) ? 0 : 3)}</span>
              <span className={styles.rowText}>
                <span className={styles.name}>{pickText(b.name, language)}</span>
                <span className={styles.meta}>{b.unit ? t(`unit.${b.unit}`) : ""}{b.expiry ? ` · ${t("expires", { date: b.expiry })}` : ""}</span>
              </span>
              <span className={`numeric ${styles.amount}`}>{b.totalCost === null ? "—" : money(b.totalCost, c, language)}</span>
            </div>
          </ListRow>
        ))}
      </AnimatePresence>
      {d.discount && <div className={styles.discountRow}><Icon icon={BadgePercent} size={18} />
        <span className={styles.name}>{d.discount.type === "percent" ? t("discount_percent", { n: formatNumber(d.discount.value, language) }) : t("discount")}</span>
        <span className={`numeric ${styles.amount}`}>−{money(d.invoice.total - d.invoice.finalTotal, c, language)}</span></div>}
      <h3 className={styles.sub}>{t("money")}</h3>
      {d.money.filter((m) => !m.isReversal).length === 0 && <p className={styles.hint}>{t("empty.money")}</p>}
      <AnimatePresence mode="popLayout" initial={false}>
        {d.money.filter((m) => !m.isReversal).map((m, i) => (
          <ListRow key={m.id} index={i}>
            <button type="button" className={`${styles.row} ${m.cancelled ? styles.cancelled : ""}`} data-help="money" disabled={m.cancelled}
              onClick={(e) => s.open({ kind: "money", money: m }, e.currentTarget.getBoundingClientRect())}>
              <span className={styles.docIcon}><Icon icon={m.cancelled ? Ban : m.type === "refund" ? Undo2 : HandCoins} size={18} /></span>
              <span className={styles.rowText}>
                <span className={styles.name}>{t(`type.${m.type}`)}</span>
                <span className={styles.meta}>{m.cancelled ? t("cancelled") : [m.method ? t(`method.${m.method}`) : "", day(m.createdAt, language), m.note ?? ""].filter(Boolean).join(" · ")}</span>
              </span>
              <span className={`numeric ${styles.amount}`}>{m.type === "refund" ? "−" : ""}{money(m.amount, m.currency, language)}</span>
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

/** Discount, Pay and Receive stock, under the invoice. */
export function InvoiceActions({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const none = !s.detail;
  return (
    <div className={styles.actions}>
      <Button touch={touch} data-help="invoice-discount" disabled={none || !s.detail?.batches.length}
        onClick={(e) => s.open({ kind: "discount" }, e.currentTarget.getBoundingClientRect())}><Icon icon={BadgePercent} />{t("discount")}</Button>
      <Button touch={touch} data-help="invoice-pay" disabled={none}
        onClick={(e) => s.open({ kind: "pay" }, e.currentTarget.getBoundingClientRect())}><Icon icon={HandCoins} />{t("pay")}</Button>
      <Button variant="primary" touch={touch} className={styles.grow} data-help="receive" disabled={none}
        onClick={(e) => s.open({ kind: "receive" }, e.currentTarget.getBoundingClientRect())}><Icon icon={PackagePlus} />{t("receive")}</Button>
    </div>
  );
}

/** The phone's Back, in a part's title bar: up one level (the invoice to the invoices, the invoices to the suppliers). */
export function BackButton({ t, s, rtl }: Pick<P, "t" | "s"> & { rtl: boolean }) {
  return <Button className={styles.titleButton} data-help="back" onClick={s.back}><Icon icon={rtl ? ArrowRight : ArrowLeft} />{t("back")}</Button>;
}
