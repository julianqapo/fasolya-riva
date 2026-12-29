// apps/staff/app/(shared)/suppliers/supplier/supplier.sections.tsx — a supplier's own page's parts (owner, 2026-12-14); each
// view arranges them: Back to Suppliers, Edit and New invoice in the top bar; four cards (what you owe them, what is overdue,
// what you bought, what you paid); the filter (All, Overdue, Not paid, Paid, each with its count) and the colour legend;
// the invoices as the shared Table (large screen: Invoice, Date, Due, Total, Paid, Left, Status; 50 at a time, sorted by the
// heading tapped) or a list (tablet, phone), each overdue one in raspberry and each paid one in green, the rest plain; and
// the invoice beside them: its state, totals, discount, due day, the products received (each line tapped to correct, return
// or delete it, its returns under it) and the money, with Discount, Pay and Receive stock. Every change opens a window
// (supplier.windows.tsx). Props in, callbacks out; no data access.
import { businessZone } from "@fasolya/services/zone";
import type { ReactNode } from "react";
import { AnimatePresence } from "motion/react";
import { BadgePercent, Ban, Barcode, CalendarClock, ChevronLeft, ChevronRight, FilePlus2, FileText, HandCoins, PackagePlus, Pencil, Truck, TriangleAlert,
  Undo2 } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { BackLink } from "@fasolya/ui/components/BackLink";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatDateTime, formatMoney, formatNumber, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import type { InvoiceFilter, InvoiceRow, InvoiceStatus } from "@fasolya/services/suppliers";
import { pickText } from "@fasolya/services/text";
import { retryHelps } from "@fasolya/services/errors";
import { useTapKey } from "@fasolya/ui/allowed";
import { daysBetween, type SupplierState } from "./supplier.logic.ts";
import styles from "./supplier.module.css";

export type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: SupplierState; touch: boolean };
export const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, language) : formatNumber(n, language));
// a moment in the business's own time zone (zone.ts), wherever the device is
export const day = (d: Date, language: Language) => formatDateTime(d, language, businessZone(), { day: "numeric", month: "short", year: "numeric" });
// a day ("YYYY-MM-DD", a due day) as it is written: read at noon UTC, so no time zone moves it to the day before or after
export const dayOf = (d: string, language: Language) => formatDateTime(new Date(`${d}T12:00:00Z`), language, "UTC", { day: "numeric", month: "short", year: "numeric" });

export function Failed({ t, text, retry, touch }: { t: T; text: string; retry: () => void; touch: boolean }) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(text)}</p>
    {retryHelps(text) && <Button touch={touch} data-help="obvious" onClick={retry}>{t("retry")}</Button>}</div>;
}

/** Back to the Suppliers list, where the title would be (CLEAR HEADERS: a page opened from another). */
export function SupplierBack({ t, rtl, s, compact = false }: Pick<P, "t" | "s"> & { rtl: boolean; compact?: boolean }) {
  return <BackLink compact={compact} rtl={rtl} label={t("to_suppliers")} name={t("to_suppliers")} data-help="obvious" onClick={s.backToSuppliers} />;
}

/** Edit and New invoice, at the end of the top bar. `edit`: Edit alone (the phone, whose New invoice is in its action bar). */
export function SupplierTools({ t, s, touch = false, edit = false }: Pick<P, "t" | "s"> & { touch?: boolean; edit?: boolean }) {
  const c = s.current;
  return (
    <>
      <Button touch={touch} className={touch ? undefined : styles.small} data-help="supplier-edit" disabled={!c}
        onClick={(e) => s.open({ kind: "supplier" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Pencil} size={touch ? 18 : 14} />{t("edit")}</Button>
      {!edit && <NewInvoice t={t} s={s} touch={touch} />}
    </>
  );
}
export function NewInvoice({ t, s, touch = false }: Pick<P, "t" | "s"> & { touch?: boolean }) {
  return <Button variant="primary" touch={touch} className={touch ? undefined : styles.small} data-help="invoice-add" disabled={!s.current?.isActive}
    onClick={(e) => s.open({ kind: "invoice" }, e.currentTarget.getBoundingClientRect())}><Icon icon={FilePlus2} size={touch ? 18 : 14} />{t("new_invoice")}</Button>;
}

/** The four cards: what you owe them (overdue in raspberry), what is overdue, what you bought and what you paid, all
 *  their invoices together in the base currency. */
export function Summary({ t, language, s }: Omit<P, "touch">) {
  const p = s.page;
  const lineSkel = <Skeleton width={88} height={12} radius={4} />;
  const card = (label: string, value: string | null, line: ReactNode, tone = "") => (
    <div className={`${styles.card} ${tone}`}>
      <span className={styles.cardLabel}>{label}</span>
      {value === null ? <Skeleton height={22} radius={6} /> : <strong className={`numeric ${styles.cardValue}`}>{value}</strong>}
      <span className={styles.cardLine}>{line}</span>
    </div>
  );
  const c = s.counts;
  return (
    <div className={styles.cards}>
      {card(t("card.due"), p ? money(Math.max(p.due, 0), s.base, language) : null,
        p && p.due < 0 ? t("card.due_back", { amount: money(-p.due, s.base, language) }) : c ? t("card.due_line", { n: formatNumber(c.open + c.overdue, language) }) : lineSkel,
        p && p.due > 0 ? styles.cardMain : "")}
      {card(t("card.overdue"), p ? money(p.overdueDue, s.base, language) : null, c ? t("card.overdue_line", { n: formatNumber(c.overdue, language) }) : lineSkel,
        p && p.overdueDue > 0 ? styles.cardOverdue : "")}
      {card(t("card.bought"), p ? money(p.bought, s.base, language) : null, c ? t("card.bought_line", { n: formatNumber(c.all, language) }) : lineSkel)}
      {card(t("card.paid"), p ? money(p.paid, s.base, language) : null, c ? t("card.paid_line", { n: formatNumber(c.paid, language) }) : lineSkel, p && p.paid > 0 ? styles.cardPaid : "")}
    </div>
  );
}

/** All, Overdue, Not paid and Paid, each with how many invoices it holds (the database counts them). */
export function FilterStrip({ t, language, s }: Omit<P, "touch">) {
  const tiles = (["all", "overdue", "open", "paid"] as const).map((f) => ({ id: f, label: t(`filter.${f}`),
    count: s.counts ? formatNumber(s.counts[f], language) : undefined }));
  return <TileStrip label={t("filter.label")} data-help="invoices-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as InvoiceFilter)} />;
}

/** What each colour means, as the Floor's legend says what each table's colour means; and how many are loaded of how many. */
export function ColourLegend({ t, language, s }: Omit<P, "touch">) {
  return (
    <div className={styles.legend}>
      {(["overdue", "open", "paid"] as const).map((k) => <span key={k} className={`${styles.state} ${styles[k]}`}><i className={styles.dot} />{t(`legend.${k}`)}</span>)}
      {s.paging.total > 0 && <span className={styles.legendEnd}>{t("legend.count", { n: loadedOf(t, language, s.paging) })}</span>}
    </div>
  );
}

/** An invoice's state in its colour: "Overdue 13 days" (raspberry), "Not paid" (plain), "Paid" (green). */
export function StatusBadge({ t, language, status, daysLate }: { t: T; language: Language; status: InvoiceStatus; daysLate: number | null }) {
  return (
    <span className={`${styles.badge} ${styles[status]}`}><i className={styles.dot} />
      {status === "overdue" && daysLate !== null ? t("status.overdue_days", { n: formatNumber(daysLate, language) }) : t(`status.${status}`)}</span>
  );
}

/** The columns: every one sorts (the database sorts, list_supplier_invoices). */
const columns = (t: T): Column[] => [{ id: "number", label: t("col.invoice"), sortable: true }, { id: "date", label: t("col.date"), sortable: true },
  { id: "due", label: t("col.due"), sortable: true }, { id: "total", label: t("col.total"), end: true, sortable: true },
  { id: "paid", label: t("col.paid"), end: true, sortable: true }, { id: "left", label: t("col.left"), end: true, sortable: true },
  { id: "status", label: t("col.status"), sortable: true }];

/** No invoice yet ("Tap New invoice" only for a login that may press it), or none in this filter. */
function Empty({ t, s }: { t: T; s: SupplierState }) {
  const none = useTapKey("empty.invoices", "invoice-add");
  return <div className={styles.empty}><Icon icon={FileText} /><p>{t(s.filter === "all" ? none : `empty.${s.filter}`)}</p></div>;
}

/** The large screen: the invoices in the shared Table, each row in its state's colour; a tap shows it beside them. */
export function InvoiceTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} text={s.loadError} retry={s.retry} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.loading && s.shown.length === 0 && <Empty t={t} s={s} />}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={7}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.shown.map((x) => (
        <tr key={x.id} className={styles[`row_${x.status}`]} data-help="invoice" aria-selected={s.shownInvoice === x.id} tabIndex={0}
          onClick={() => s.pickInvoice(x.id)} onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pickInvoice(x.id); } }}>
          <td><b className={styles.cellName}>{formatNumber(x.number, language)}</b></td>
          <td className={styles.subCell}>{day(x.createdAt, language)}</td>
          <td className={x.status === "overdue" ? styles.dueLate : styles.subCell}>{x.dueDate ? dayOf(x.dueDate, language) : "—"}</td>
          <td className={`numeric ${styles.r}`}>{money(x.finalTotal, x.currency, language)}</td>
          <td className={`numeric ${styles.r}`}>{money(x.paid, x.currency, language)}</td>
          <td className={`numeric ${styles.r} ${styles.cellName}`}>{x.left > 0 ? money(x.left, x.currency, language) : "—"}</td>
          <td><StatusBadge t={t} language={language} status={x.status} daysLate={x.daysLate} /></td>
        </tr>
      ))}
    </Table>
  );
}

/** One invoice in the list (tablet, phone): its number and date, its state, what is left and its total. */
function InvoiceItem({ t, language, x, chosen, onPick, rtl }: { t: T; language: Language; x: InvoiceRow; chosen: boolean; onPick: () => void; rtl: boolean }) {
  const Next = rtl ? ChevronLeft : ChevronRight;
  return (
    <button type="button" className={`${styles.insetRow} ${styles[`row_${x.status}`]} ${chosen ? styles.sel : ""}`} data-help="invoice"
      aria-pressed={chosen} onClick={onPick}>
      <span className={styles.rowText}>
        <span className={styles.cellName}>{t("invoice", { n: formatNumber(x.number, language) })}</span>
        <span className={styles.subCell}>{day(x.createdAt, language)}{x.dueDate ? ` · ${t("due_on", { date: dayOf(x.dueDate, language) })}` : ""}</span>
        <StatusBadge t={t} language={language} status={x.status} daysLate={x.daysLate} />
      </span>
      <span className={styles.rowEnd}>
        <span className={`numeric ${styles.amount}`}>{money(x.left > 0 ? x.left : x.finalTotal, x.currency, language)}</span>
        <span className={styles.subCell}>{x.left > 0 ? t("left_of", { total: money(x.finalTotal, x.currency, language) }) : t("total")}</span>
      </span>
      <span className={styles.chev}><Icon icon={Next} size={16} /></span>
    </button>
  );
}

/** The tablet and the phone: the invoices as one rounded list with its sort above it. */
export function InvoiceList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Failed t={t} text={s.loadError} retry={s.retry} touch />;
  if (!s.loading && s.shown.length === 0) return <Empty t={t} s={s} />;   // the message alone, centred in the page's part (STRICT SCREEN RULES 23)
  return (
    <>
      {/* how many are loaded of how many is said once, in the colour legend */}
      <div className={styles.listHead}><SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} /></div>
      <div className={styles.inset}>
        {s.loading && [0, 1, 2].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.shown.map((x, i) => (
            <ListRow key={x.id} index={i}>
              <InvoiceItem t={t} language={language} x={x} rtl={rtl} chosen={chosen && s.shownInvoice === x.id} onPick={() => s.pickInvoice(x.id)} />
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

/** The supplier could not be found (a wrong link, or removed meanwhile): the page's one message, with the way back. */
export function SupplierGone({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <div className={styles.empty} role="alert"><Icon icon={Truck} /><p>{t(s.supplierError ?? "error.UNKNOWN")}</p>
      {s.supplierError && s.supplierError !== "error.NOT_FOUND" && retryHelps(s.supplierError) && <Button touch={touch} data-help="obvious" onClick={s.retrySupplier}>{t("retry")}</Button>}
      <Button touch={touch} data-help="obvious" onClick={s.backToSuppliers}>{t("to_suppliers")}</Button></div>
  );
}

/** The invoice beside the invoices (the phone: its own screen with Back): its state, totals and due day, the products
 *  received, the discount and the money; Discount, Pay and Receive stock under it. */
export function InvoicePanel({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const noBatches = useTapKey("empty.batches", "receive");
  const d = s.detail;
  const inv = s.inv;
  const head = (
    <div className={styles.head}>
      {back && <BackLink className={styles.back} rtl={back.rtl} label={t("to_invoices")} data-help="obvious" onClick={s.backToInvoices} />}
      <b className={styles.headTitle}>{inv ? t("invoice", { n: formatNumber(inv.number, language) }) : t("invoice_title")}</b>
      {inv && s.invStatus && <span className={styles.headLine}>
        <StatusBadge t={t} language={language} status={s.invStatus} daysLate={s.invStatus === "overdue" && inv.dueDate && s.today ? daysBetween(inv.dueDate, s.today) : null} />
        <span className={styles.subCell}>{day(inv.createdAt, language)}</span></span>}
    </div>
  );
  let body;
  if (s.shownInvoice === null) body = s.loading ? null : <div className={styles.empty}><Icon icon={FileText} /><p>{t("pick_invoice")}</p></div>;
  else if (s.detailError) body = <Failed t={t} text={s.detailError} retry={s.retryDetail} touch={touch} />;
  else if (!d || !inv) body = <div className={styles.list}>{[0, 1, 2].map((i) => <Skeleton key={i} height={64} radius={14} />)}</div>;
  else {
    const c = inv.currency;
    const off = inv.total - inv.finalTotal;
    const fact = (label: string, value: string, tone = "") => (
      <div className={`${styles.fact} ${tone}`}><span>{label}</span><strong className="numeric">{value}</strong></div>);
    const late = s.invStatus === "overdue";
    body = (
      <div className={styles.list}>
        <div className={styles.facts}>
          {fact(t("total"), money(inv.finalTotal, c, language))}
          {fact(t("paid_so_far"), money(inv.paid, c, language), inv.paid > 0 ? styles.factDone : "")}
          {fact(t("left"), money(s.left, c, language), s.left > 0 ? (late ? styles.factLate : styles.factDue) : styles.factDone)}
        </div>
        <button type="button" className={`${styles.dueRow} ${late ? styles.dueRowLate : ""}`} data-help="due-edit" disabled={s.invStatus === "paid" && !inv.dueDate}
          onClick={(e) => s.open({ kind: "due" }, e.currentTarget.getBoundingClientRect())}>
          <Icon icon={CalendarClock} size={18} />
          <span className={styles.rowText}><span className={styles.name}>{inv.dueDate ? t("due_on", { date: dayOf(inv.dueDate, language) }) : t("no_due")}</span>
            <span className={styles.meta}>{inv.dueDate && s.today && !inv.isPaid
              ? (late ? t("due_late", { n: formatNumber(daysBetween(inv.dueDate, s.today), language) })
                : daysBetween(s.today, inv.dueDate) === 0 ? t("due_today") : t("due_in", { n: formatNumber(daysBetween(s.today, inv.dueDate), language) }))
              : inv.isPaid ? t("status.paid") : t("due_hint")}</span></span>
          <span className={styles.change}>{t(inv.dueDate ? "change" : "set")}</span>
        </button>
        <h3 className={styles.sub}>{t("stock_received")}</h3>
        {d.batches.length === 0 && <p className={styles.hint}>{t(noBatches)}</p>}
        {/* the batches as one compact list (owner, 2026-12-14: "as a list so it does not take time"): each line what was bought,
            how many at what each, how many are still in stock, its expiry and the barcode on its box; tapped, its window
            (correct, return, delete: owner, 2026-12-19), and under it what was returned, each tapped to cancel it */}
        {d.batches.length > 0 && <div className={styles.batches}>
          <AnimatePresence mode="popLayout" initial={false}>
            {d.batches.map((b, i) => {
              const n = (x: number) => formatNumber(x, language, Number.isInteger(x) ? 0 : 3);
              const unit = b.unit ? ` ${t(`unit.${b.unit}`)}` : "";
              const each = b.totalCost !== null && b.quantity > 0 ? ` × ${money(b.totalCost / b.quantity, c, language)}` : "";
              return (
                <ListRow key={b.id} index={i}>
                  <button type="button" className={styles.batch} data-help="invoice-line"
                    onClick={(e) => s.open({ kind: "line", batch: b }, e.currentTarget.getBoundingClientRect())}>
                    <span className={styles.name}>{pickText(b.name, language)}</span>
                    <span className={`numeric ${styles.amount}`}>{b.totalCost === null ? "—" : money(b.totalCost, c, language)}</span>
                    <span className={`numeric ${styles.batchLine}`}>
                      <span dir="auto">{n(b.quantity)}{unit}{each}</span>
                      <span className={b.left > 0 ? styles.batchLeft : ""}>{t("in_stock", { n: n(b.left) })}</span>
                      {b.expiry && <span>{t("expires", { date: dayOf(b.expiry, language) })}</span>}
                      {b.barcode && <span className={styles.batchCode}><Icon icon={Barcode} size={14} /><span dir="ltr">{b.barcode}</span></span>}
                    </span>
                  </button>
                  {b.returns.map((r) => (
                    <button key={r.id} type="button" className={`${styles.returnRow} ${r.cancelled ? styles.cancelled : ""}`} data-help="line-return-row"
                      disabled={r.cancelled || !s.canReturn} onClick={(e) => s.open({ kind: "return", batch: b, ret: r }, e.currentTarget.getBoundingClientRect())}>
                      <Icon icon={r.cancelled ? Ban : Undo2} size={16} flip={!r.cancelled} />
                      <span className={`numeric ${styles.amount}`} dir="auto">{t("returned", { n: `${n(r.quantity)}${unit}` })}</span>
                      <span className={styles.meta}>
                        {(r.cancelled || r.note) && <span>{`${r.cancelled ? t("cancelled") : r.note} ·`}</span>}
                        {/* the day stays whole when the row is narrow: "Dec 19, 2026", never "Dec 19," over "2026" */}
                        <span className={styles.day}>{day(r.createdAt, language)}</span></span>
                    </button>
                  ))}
                </ListRow>
              );
            })}
          </AnimatePresence>
        </div>}
        {d.discount && <div className={styles.discountRow}><Icon icon={BadgePercent} size={18} />
          <span className={styles.name}>{d.discount.type === "percent" ? t("discount_percent", { n: formatNumber(d.discount.value, language) }) : t("discount")}</span>
          <span className={`numeric ${styles.amount}`}><bdi dir="ltr">{`−${money(off, c, language)}`}</bdi></span></div>}
        {(d.discount || d.batches.length > 0) && <div className={styles.sumRow}>
          <span>{t("before_discount")}</span><span className="numeric">{money(inv.total, c, language)}</span>
          <span>{t("discount")}</span><span className="numeric">{off > 0 ? <bdi dir="ltr">{`−${money(off, c, language)}`}</bdi> : "—"}</span>
          <b>{t("total")}</b><b className="numeric">{money(inv.finalTotal, c, language)}</b></div>}
        <h3 className={styles.sub}>{t("money")}</h3>
        {d.money.filter((m) => !m.isReversal).length === 0 && <p className={styles.hint}>{t("empty.money")}</p>}
        <AnimatePresence mode="popLayout" initial={false}>
          {d.money.filter((m) => !m.isReversal).map((m, i) => (
            <ListRow key={m.id} index={i}>
              <button type="button" className={`${styles.row} ${m.cancelled ? styles.cancelled : ""}`} data-help="money" disabled={m.cancelled}
                onClick={(e) => s.open({ kind: "money", money: m }, e.currentTarget.getBoundingClientRect())}>
                <span className={styles.docIcon}><Icon icon={m.cancelled ? Ban : m.type === "refund" ? Undo2 : HandCoins} size={18} flip={!m.cancelled && m.type === "refund"} /></span>
                <span className={styles.rowText}>
                  <span className={styles.name}>{t(`type.${m.type}`)}</span>
                  <span className={styles.meta}>{m.cancelled ? t("cancelled") : [m.method ? t(`method.${m.method}`) : "", day(m.createdAt, language), m.note ?? ""].filter(Boolean).join(" · ")}</span>
                </span>
                <span className={`numeric ${styles.amount}`}><bdi dir="ltr">{`${m.type === "refund" ? "−" : ""}${money(m.amount, m.currency, language)}`}</bdi></span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
    );
  }
  return (
    <aside className={styles.detail}>
      {head}
      <div className={styles.lines}>{body}</div>
      {!back && <div className={styles.acts}><InvoiceActions t={t} s={s} touch={touch} /></div>}
    </aside>
  );
}

/** Discount, Pay and Receive stock, under the invoice (the phone: in its action bar). */
export function InvoiceActions({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const none = !s.detail;
  return (
    <>
      <Button touch={touch} data-help="invoice-discount" disabled={none || !s.detail?.batches.length}
        onClick={(e) => s.open({ kind: "discount" }, e.currentTarget.getBoundingClientRect())}><Icon icon={BadgePercent} />{t("discount")}</Button>
      <Button touch={touch} data-help="invoice-pay" disabled={none}
        onClick={(e) => s.open({ kind: "pay" }, e.currentTarget.getBoundingClientRect())}><Icon icon={HandCoins} />{t("pay")}</Button>
      <Button variant="primary" touch={touch} data-help="receive" disabled={none}
        onClick={(e) => s.open({ kind: "receive" }, e.currentTarget.getBoundingClientRect())}><Icon icon={PackagePlus} />{t("receive")}</Button>
    </>
  );
}
