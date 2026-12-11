// apps/staff/app/(shared)/suppliers/suppliers.sections.tsx — the Suppliers page's parts, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27); each view arranges them: + Supplier at the end of the top bar; the
// suppliers as the shared Table (large screen: Supplier, Email, Invoices, You owe; 50 at a time, sorted by the heading
// tapped) or a list (tablet, phone); "4 of 4 suppliers · You owe: X" under it; the chosen supplier in the detail column
// (what you owe them, their invoices newest first, Edit and New invoice); and an invoice opened in its window (the stock
// received, the money paid; Discount, Pay and Receive stock). Every change opens a window (suppliers.windows.tsx).
// Props in, callbacks out; no data access.
import { businessZone } from "@fasolya/services/zone";
import { AnimatePresence } from "motion/react";
import { BadgePercent, Ban, ChevronLeft, ChevronRight, FilePlus2, FileText, HandCoins, PackagePlus, Plus, Truck, TriangleAlert, Undo2 } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal } from "@fasolya/ui/components/Modal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatDateTime, formatMoney, formatNumber, isolate, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import { pickText } from "@fasolya/services/text";
import { invoiceLeft } from "@fasolya/services/suppliers";
import type { SuppliersState } from "./suppliers.logic.ts";
import styles from "./suppliers.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { suppliersWindows } from "./suppliers.help.ts";
import { BackLink } from "@fasolya/ui/components/BackLink";
import { useTapKey } from "@fasolya/ui/allowed";

export type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: SuppliersState; touch: boolean };
export const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, language) : "");
// dates in the business's own time zone (zone.ts), wherever the device is
export const day = (d: Date, language: Language) => formatDateTime(d, language, businessZone(), { day: "numeric", month: "short" });

function Failed({ t, text, retry, touch }: { t: T; text: string; retry: () => void; touch: boolean }) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(text)}</p>
    {retryHelps(text) && <Button touch={touch} data-help="obvious" onClick={retry}>{t("retry")}</Button>}</div>;
}

/** + Supplier: small, at the end of the top bar (the phone: under the large title). */
export function AddSupplier({ t, s, touch = false }: Pick<P, "t" | "s"> & { touch?: boolean }) {
  return <Button variant="primary" touch={touch} className={touch ? undefined : styles.small} data-help="supplier-add"
    onClick={(e) => s.open({ kind: "supplier", supplier: null }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} />{t("add_supplier")}</Button>;
}

/** The columns; Invoices and You owe sort only for a login with a supplier money permission (FINANCE READ RULE). */
const columns = (t: T, s: SuppliersState): Column[] => [{ id: "name", label: t("col.supplier"), sortable: true },
  { id: "email", label: t("col.email"), sortable: true }, { id: "invoices", label: t("col.invoices"), end: true, sortable: s.moneySeen },
  { id: "due", label: t("col.due"), end: true, sortable: s.moneySeen }];
/** No supplier yet; "Tap Add supplier" only for a login that may press it (useTapKey). */
function Empty({ t }: { t: T }) {
  return <div className={styles.empty}><Icon icon={Truck} /><p>{t(useTapKey("empty.all", "supplier-add"))}</p></div>;
}

/** The large screen: the suppliers in the shared Table, as designed. */
export function SupplierTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} text={s.loadError} retry={s.retry} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t, s)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.loading && s.shown.length === 0 && <Empty t={t} />}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={4}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.shown.map((x) => (
        <tr key={x.id} className={x.isActive ? "" : styles.off} data-help="supplier" aria-selected={s.current?.id === x.id} tabIndex={0}
          onClick={() => s.pick(x.id)} onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(x.id); } }}>
          <td><b className={styles.cellName}>{isolate(x.name)}</b></td>
          <td className={styles.subCell} dir="ltr">{x.email ?? "—"}</td>
          <td className={`numeric ${styles.r}`}>{x.invoices === null ? "—" : formatNumber(x.invoices, language)}</td>
          <td className={`numeric ${styles.r}`}>{!s.moneySeen || x.due <= 0 ? "—" : money(x.due, s.base, language)}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same suppliers as one rounded list, its sort and "50 of 80" above it. */
export function SupplierList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Failed t={t} text={s.loadError} retry={s.retry} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  if (!s.loading && s.shown.length === 0) return <Empty t={t} />;   // nothing to show: the message alone, centred in the page's part (STRICT SCREEN RULES 23)
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t, s)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.loading && [0, 1, 2].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.shown.map((x, i) => (
            <ListRow key={x.id} index={i}>
              <button type="button" className={`${styles.insetRow} ${chosen && s.current?.id === x.id ? styles.sel : ""} ${x.isActive ? "" : styles.off}`}
                data-help="supplier" aria-pressed={chosen ? s.current?.id === x.id : undefined} onClick={() => s.pick(x.id)}>
                <span className={styles.rowText}><span className={styles.cellName}>{isolate(x.name)}</span>
                  <span className={styles.subCell} dir="ltr">{x.email ?? t("no_email")}</span></span>
                <span className={`numeric ${styles.amount}`}>{!s.moneySeen || x.due <= 0 ? "—" : money(x.due, s.base, language)}</span>
                <span className={styles.chev}><Icon icon={Next} size={16} /></span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

/** Under the table: how many are loaded of how many, and what is owed to all of them (for a money permission). */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return (
    <div className={styles.legend}><span>{t("legend", { n: loadedOf(t, language, s.paging) })}</span>
      {s.due !== null && <span className={`numeric ${styles.legendEnd}`}>{t("you_owe_all", { amount: money(s.due, s.base, language) })}</span>}</div>
  );
}

/** The chosen supplier in the detail column (on the phone, its own screen with Back): its email, name and what you owe
 *  it; its invoices, newest first (a tap opens the invoice in its window); Edit and New invoice. */
export function SupplierDetail({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const noInvoices = useTapKey("empty.invoices", "invoice-add");
  const c = s.current;
  if (!c) return <aside className={styles.detail}>{!s.loading && <div className={styles.empty}><Icon icon={Truck} /><p>{t("pick_supplier")}</p></div>}</aside>;
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <BackLink className={styles.back} rtl={back.rtl} label={t("title")} data-help="obvious" onClick={() => s.pick(null)} />}
        <span className={styles.headSub} dir="ltr">{c.email ?? t("no_email")}</span>
        <b className={styles.headTitle}>{isolate(c.name)}</b>
        {s.moneySeen && <span className={`numeric ${styles.headLine}`}>{c.due > 0 ? t("you_owe", { amount: money(c.due, s.base, language) }) : t("nothing_owed")}</span>}
      </div>
      <div className={styles.lines}>
        <div className={styles.sec}>{t("invoices_newest")}</div>
        {s.invoicesError && <Failed t={t} text={s.invoicesError} retry={s.retryInvoices} touch={touch} />}
        {!s.invoicesError && s.invoices === null && [0, 1].map((i) => <div key={i} className={styles.row}><Skeleton height={20} radius={6} /></div>)}
        {s.invoices?.length === 0 && <div className={styles.row}><span>{t(noInvoices)}</span></div>}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.invoices?.map((x, i) => {
            const left = invoiceLeft(x);
            return (
              <ListRow key={x.id} index={i}>
                <button type="button" className={styles.invoiceRow} data-help="invoice" onClick={() => s.pickInvoice(x.id)}>
                  <span className={styles.rowText}><span>{t("invoice", { n: formatNumber(x.number, language) })}</span>
                    <span className={styles.subCell}>{day(x.createdAt, language)}</span></span>
                  <span className={`${styles.badge} ${left > 0 ? styles.badgeOwes : styles.badgePaid}`}>
                    {left > 0 ? t("owes", { amount: money(left, x.currency, language) }) : t("paid")}</span>
                  <span className={`numeric ${styles.amount}`}>{money(x.finalTotal, x.currency, language)}</span>
                </button>
              </ListRow>
            );
          })}
        </AnimatePresence>
      </div>
      <div className={styles.acts}>
        <Button touch={touch} data-help="supplier-edit" onClick={(e) => s.open({ kind: "supplier", supplier: c }, e.currentTarget.getBoundingClientRect())}>{t("edit")}</Button>
        <Button variant="primary" touch={touch} data-help="invoice-add" disabled={!c.isActive}
          onClick={(e) => s.open({ kind: "invoice" }, e.currentTarget.getBoundingClientRect())}><Icon icon={FilePlus2} />{t("new_invoice")}</Button>
      </div>
    </aside>
  );
}

/** An invoice in its window (ADD AND CHANGE IN A WINDOW): what it is, the stock received and the money paid; its
 *  Discount, Pay and Receive stock open their own windows over it. */
export function InvoiceWindow({ t, language, s, touch }: P) {
  return (
    <Modal help={{ of: suppliersWindows.windows.invoice, t }} open={s.pickedInvoice !== null} onClose={s.closeInvoice} wide icon={FileText} closeLabel={t("close")}
      title={s.inv ? t("invoice", { n: formatNumber(s.inv.number, language) }) : t("invoice_title")} context={s.current?.name ?? t("title")}
      footer={<InvoiceActions t={t} s={s} touch={touch} />}>
      <InvoiceDetail t={t} language={language} s={s} touch={touch} />
    </Modal>
  );
}

/** The picked invoice: its totals, the stock received on it, and the money paid. */
export function InvoiceDetail({ t, language, s, touch }: P) {
  const noBatches = useTapKey("empty.batches", "receive");
  if (!s.pickedInvoice) return <div className={styles.empty}><Icon icon={FileText} /><p>{t("pick_invoice")}</p></div>;
  if (s.detailError) return <Failed t={t} text={s.detailError} retry={s.retryDetail} touch={touch} />;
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
      {d.batches.length === 0 && <p className={styles.hint}>{t(noBatches)}</p>}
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
      <Button variant="primary" touch={touch} data-help="receive" disabled={none}
        onClick={(e) => s.open({ kind: "receive" }, e.currentTarget.getBoundingClientRect())}><Icon icon={PackagePlus} />{t("receive")}</Button>
    </div>
  );
}

