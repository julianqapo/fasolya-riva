// apps/staff/app/(shared)/inventory/inventory.sections.tsx — the Inventory page's parts, as designed in parked/apple-design/
// (owner, 2026-11-27); each view arranges them: the filter, the search and Made batch in the top bar; the products as one
// dense table (large screen: section, what is left with its bar, cost each, value, soonest expiry, Low or Out) or a
// rounded list (tablet, phone), the count and the stock's value under them; and the chosen product on the right: Stock
// out, Correct and Delete for the chosen batch (Correct and Delete only for a batch made here: a bought one is fixed on its
// invoice, owner 2026-12-19), its batches (supplier, a bar of what is left) and the stock taken out. Every change opens a
// window (inventory.windows.tsx). Props in, callbacks out; no data access.
import { businessZone, dateField } from "@fasolya/services/zone";
import { AnimatePresence } from "motion/react";
import { Boxes, ChevronLeft, ChevronRight, Plus, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatDateTime, formatMoney, formatNumber, formatQuantity, formatUnitCost, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import { DETAIL_PAGE, isLow, type StockItem } from "@fasolya/services/inventory";
import { pickText } from "@fasolya/services/text";
import type { InventoryState } from "./inventory.logic.ts";
import styles from "./inventory.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { BackLink } from "@fasolya/ui/components/BackLink";
import { SearchField as SharedSearch } from "@fasolya/ui/components/SearchField";

export type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: InventoryState; touch: boolean };
export const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, language) : "");
/** The cost of one unit: a gram of flour shows its $0.00036, never $0 (UNIT COST RULE, 0349). */
const unitCost = (n: number, c: Currency | null, language: Language) => (c ? formatUnitCost(n, c.code, language) : "");
/** A quantity with only the decimals it has (2, 2.5, 0.125): the shared formatQuantity. */
export const qty = formatQuantity;

/** All, In stock, Low (at or below the number set for it) and Out in the top bar, each with its count. */
export function FilterStrip({ t, language, s }: Omit<P, "touch">) {
  const tiles = (["all", "in", "low", "out"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="inventory-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

/** The search: Apple's grey field (in the top bar on a large screen; under the large title on a tablet and a phone). */
export function SearchField({ t, s, wide = false }: Pick<P, "t" | "s"> & { wide?: boolean }) {
  return (
    <SharedSearch label={t("search")} value={s.search} onChange={s.setSearch} width={180} wide={wide} />
  );
}

/** Made batch: a batch made in-house (bought stock comes in on a supplier's invoice). Small in the top bar, or under the thumb. */
export function ProduceButton({ t, s, touch, small = false }: Pick<P, "t" | "s" | "touch"> & { small?: boolean }) {
  // small only under a pointer: on a touch screen it is the shared touch button (36px, its 48px touch that does not show)
  return <Button touch={touch} className={small && !touch ? styles.small : undefined} data-help="produce" disabled={!s.current || !s.can.receive}
    onClick={(e) => s.open({ kind: "produce" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} />{t("produce")}</Button>;
}

/** What is left as a short bar: green, orange when Low, empty when Out (always beside the number, never colour alone). */
function Bar({ share, out, low }: { share: number; out?: boolean; low?: boolean }) {
  return <span className={`${styles.bar} ${low ? styles.barLow : ""}`} aria-hidden><i style={{ transform: `scaleX(${out ? 0 : share})` }} /></span>;
}

/** How many of the units left are expired ("5 expired"), beside what is left (EXPIRED STOCK RULE; owner, 2026-12-15). */
const expiredOf = (t: T, x: StockItem, language: Language) => (x.expired > 0 ? t("state.expired", { n: qty(x.expired, language) }) : null);

/** The number at which it is Low ("warns at 5"), beside what is left (LOW STOCK RULE; owner, 2026-12-15). */
const limitOf = (t: T, x: StockItem, language: Language) => (x.lowLimit === null ? null : t("low_limit", { n: qty(x.lowLimit, language) }));

/** Out, Low or Off beside a product, never colour alone. */
function State({ t, x }: { t: T; x: StockItem }) {
  if (x.left <= 0) return <span className={`${styles.badge} ${styles.badgeOut}`}>{t("state.out")}</span>;
  if (isLow(x)) return <span className={`${styles.badge} ${styles.badgeLow}`}>{t("state.low")}</span>;
  if (!x.isActive) return <span className={styles.badge}>{t("state.off")}</span>;
  return null;
}

/** A batch's date ("2026-11-28") as the playground shows it: "28 Nov". A plain date has no time zone: it is read and
 *  shown as the same calendar day in UTC, so no device or business zone can move it to the day before. */
const short = (iso: string, language: Language) => formatDateTime(new Date(`${iso}T12:00:00Z`), language, "UTC",
  { day: "numeric", month: "short",
    // another year is said: "28 Nov" alone read the same for a batch a year past its date
    ...(iso.slice(0, 4) === dateField(new Date(), businessZone()).slice(0, 4) ? {} : { year: "numeric" }) });
// moments (a batch received) in the business's own time zone (zone.ts), wherever the device is
const shortDay = (d: Date, language: Language) => formatDateTime(d, language, businessZone(), { day: "numeric", month: "short" });

function Problem({ t, s, touch }: Omit<P, "language">) {
  return <div className={touch ? styles.empty : `${styles.empty} ${styles.problem}`} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError ?? "")}</p>
    {retryHelps(s.loadError) && <Button touch={touch} data-help="obvious" onClick={s.retry}>{t("retry")}</Button>}</div>;
}

/** The table's columns: each sorts the whole table when its heading is tapped (STRICT SCREEN RULES 18); cost and value only
 *  for a login that sees costs (COST READ RULE), so the order never tells the others what costs most. */
const columns = (t: T, s: InventoryState): Column[] => [
  { id: "name", label: t("col.product"), sortable: true }, { id: "section", label: t("col.section"), sortable: true },
  { id: "left", label: t("col.left"), end: true, sortable: true }, { id: "bar", label: "" },
  { id: "cost", label: t("col.cost"), end: true, sortable: s.costsSeen }, { id: "value", label: t("col.value"), end: true, sortable: s.costsSeen },
  { id: "expiry", label: t("col.expiry"), sortable: true }, { id: "state", label: "" }];

/** The large screen: every product in one dense table, as in the playground: Product, Section, Left with its bar, Cost
 *  each, Value, Soonest expiry and its state; 50 at a time as the person scrolls, sorted by the heading they tapped. */
export function StockTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Problem t={t} s={s} touch={false} />;
  const unit = (x: StockItem) => t(`unit.${x.unit}`);
  return (
    <Table t={t} language={language} columns={columns(t, s)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.loading && s.shown.length === 0 && <div className={styles.empty}><Icon icon={Boxes} /><p>{t(s.search ? "empty.search" : `empty.${s.filter}`)}</p></div>}>
          {s.loading && [0, 1, 2, 3].map((i) => <tr key={i}><td colSpan={8}><Skeleton height={20} radius={6} /></td></tr>)}
          {s.shown.map((x) => (
            <tr key={x.id} className={`${s.picked === x.id ? styles.sel : ""} ${x.isActive ? "" : styles.off} ${isLow(x) ? styles.low : ""}`} data-help="stock-item"
              aria-selected={s.picked === x.id} tabIndex={0} onClick={() => s.pick(x.id)}
              onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(x.id); } }}>
              <td><b className={styles.cellName}>{pickText(x.name, language)}</b></td>
              <td className={styles.subCell}>{x.section ? pickText(x.section, language) : "—"}</td>
              <td className={`numeric ${styles.r}`}>{t("qty_unit", { n: qty(x.left, language), unit: unit(x) })}
                {x.lowLimit !== null && <span className={styles.limit}>{limitOf(t, x, language)}</span>}
                {x.expired > 0 && <span className={styles.expired}>{expiredOf(t, x, language)}</span>}</td>
              <td><Bar share={x.share} out={x.left <= 0} low={isLow(x)} /></td>
              <td className={`numeric ${styles.r}`}>{x.costEach === null ? "—" : unitCost(x.costEach, s.base, language)}</td>
              <td className={`numeric ${styles.r}`}>{x.value === null ? "—" : money(x.value, s.base, language)}</td>
              <td>{x.expiry ? short(x.expiry, language) : "—"}</td>
              <td className={styles.r}><State t={t} x={x} /></td>
            </tr>
          ))}
    </Table>
  );
}

/** Under the table: how many products are loaded of how many match, their batches, and the stock's value (over every
 *  matching product, counted by the database). */
export function Legend({ t, language, s }: Omit<P, "touch">) {
  return (
    <div className={styles.legend}>
      <span>{t("legend.totals", { n: loadedOf(t, language, s.paging), b: t("batches_n", { n: formatNumber(s.totals.batches, language) }) })}</span>
      {s.totals.value !== null && <span className={`numeric ${styles.legendEnd}`}>{t("legend.value", { amount: money(s.totals.value, s.base, language) })}</span>}
    </div>
  );
}

/** The tablet and the phone: the products in one rounded white list on the page's grey (its section under the name, its
 *  state, the bar and what is left); the chosen one (tablet) filled. */
export function StockList({ t, language, s, touch, rtl, chosen = true }: P & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Problem t={t} s={s} touch={touch} />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  return (
    <>
    <div className={styles.listHead}>
      <SortPicker t={t} columns={columns(t, s)} sort={s.sort} onSort={s.setSort} />
      {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
    </div>
    <div className={styles.inset}>
      {s.loading && [0, 1, 2, 3].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
      {!s.loading && s.shown.length === 0 && <div className={styles.empty}><Icon icon={Boxes} /><p>{t(s.search ? "empty.search" : `empty.${s.filter}`)}</p></div>}
      <AnimatePresence mode="popLayout" initial={false}>
        {s.shown.map((x, i) => (
          <ListRow key={x.id} index={i}>
            <button type="button" className={`${styles.insetRow} ${chosen && s.picked === x.id ? styles.sel : ""} ${x.isActive ? "" : styles.off} ${isLow(x) ? styles.low : ""}`}
              data-help="stock-item" aria-pressed={chosen ? s.picked === x.id : undefined} onClick={() => s.pick(x.id)}>
              <span className={styles.rowText}><span>{pickText(x.name, language)}</span>
                {x.section && <span className={styles.subCell}>{pickText(x.section, language)}</span>}
                {x.lowLimit !== null && <span className={styles.limit}>{limitOf(t, x, language)}</span>}
                {x.expired > 0 && <span className={styles.expired}>{expiredOf(t, x, language)}</span>}</span>
              <State t={t} x={x} />
              <Bar share={x.share} out={x.left <= 0} low={isLow(x)} />
              <span className={`numeric ${styles.rowLeft}`}>{t("qty_unit", { n: qty(x.left, language), unit: t(`unit.${x.unit}`) })}</span>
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

/** The chosen product: its heading, Stock out / Correct / Delete for the chosen batch, its batches (newest first; tap one
 *  to choose it) and the stock taken out of them. */
export function StockDetail({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const c = s.current;
  if (!c) return <aside className={styles.detail}><div className={styles.empty}><Icon icon={Boxes} /><p>{t("pick")}</p></div></aside>;
  const d = s.detail;
  const unit = t(`unit.${c.unit}`);
  const b0 = s.batch;
  const left = t("left_line", { n: qty(c.left, language), unit });
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <BackLink className={styles.back} rtl={back.rtl} label={t("title")} data-help="obvious" onClick={s.back} />}
        <span className={styles.headSub}>{c.section ? t("section_kept", { section: pickText(c.section, language), unit }) : t("kept_in", { unit })}</span>
        <b className={styles.headTitle}>{pickText(c.name, language)}</b>
        <span className={`numeric ${styles.headLine}`}>{c.value === null ? left : `${left} · ${money(c.value, s.base, language)}`}</span>
        {c.expired > 0 && <span className={styles.expired}>{expiredOf(t, c, language)}</span>}
        {/* the product's own warning number, set or changed here (LOW STOCK RULE) */}
        <div className={styles.limitLine}>
          <span className={styles.subCell}>{c.lowLimit === null ? t("low_limit_none") : t("low_limit_at", { n: qty(c.lowLimit, language), unit })}</span>
          <Button touch={touch} className={styles.tool} data-help="low-limit" disabled={!s.can.receive}
            onClick={(e) => s.open({ kind: "limit" }, e.currentTarget.getBoundingClientRect())}>{t(c.lowLimit === null ? "low_limit_set" : "low_limit_change")}</Button>
        </div>
      </div>
      <div className={styles.tools}>
        <Button touch={touch} className={styles.tool} data-help="batch-loss" disabled={!s.can.loss || !b0 || b0.left <= 0}
          onClick={(e) => b0 && s.open({ kind: "loss", batch: b0 }, e.currentTarget.getBoundingClientRect())}>{t("stock_out")}</Button>
        <Button touch={touch} className={styles.tool} data-help="batch-correct" disabled={!s.can.receive || !b0 || b0.source === "purchase"}
          onClick={(e) => b0 && s.open({ kind: "correct", batch: b0 }, e.currentTarget.getBoundingClientRect())}>{t("correct")}</Button>
        <Button touch={touch} variant="quietDanger" className={styles.tool} data-help="batch-remove" disabled={!s.can.receive || !b0 || b0.source === "purchase" || b0.left < b0.quantity}
          onClick={(e) => b0 && s.open({ kind: "remove", batch: b0 }, e.currentTarget.getBoundingClientRect())}>{t("delete")}</Button>
      </div>
      {/* why Correct and Delete are faded for a bought batch, and where to go instead (owner, 2026-12-19) */}
      <Reveal show={b0?.source === "purchase"}>
        <p className={styles.hint}>{b0?.invoiceNumber && b0.supplier
          ? t("bought_fix_on_invoice", { n: formatNumber(b0.invoiceNumber, language), supplier: b0.supplier })
          : t("bought_fix_elsewhere")}</p>
      </Reveal>
      <div className={styles.lines}>
        {s.detailError ? (
          <div className={styles.empty} role="alert"><p>{t(s.detailError)}</p>
            {retryHelps(s.detailError) && <Button touch={touch} data-help="obvious" onClick={() => s.retryDetail()}>{t("retry")}</Button>}</div>
        ) : (
          <>
            <div className={styles.sec}>{t("batches")}</div>
            {!d && [0, 1].map((i) => <div key={i} className={styles.batch}><Skeleton height={44} radius={6} /></div>)}
            {d?.batches.length === 0 && <p className={styles.hint}>{t("empty.batches")}</p>}
            <AnimatePresence mode="popLayout" initial={false}>
              {d?.batches.map((b, i) => {
                const share = b.quantity > 0 ? Math.min(1, Math.max(0, b.left / b.quantity)) : 0;
                const name = b.source === "purchase"
                  ? [b.invoiceNumber === null ? t("bought_plain") : t("bought", { n: formatNumber(b.invoiceNumber, language) }), b.supplier].filter(Boolean).join(" · ") : t("made_here");
                return (
                  <ListRow key={b.id} index={i}>
                    <button type="button" className={`${styles.batch} ${b0?.id === b.id ? styles.batchOn : ""} ${b.left <= 0 ? styles.batchEmpty : ""}`}
                      data-help="batch" aria-pressed={b0?.id === b.id} onClick={() => s.chooseBatch(b.id)}>
                      <span className={styles.top2}><b>{name}</b><span className={styles.subCell}>{shortDay(b.createdAt, language)}</span></span>
                      <Bar share={share} low={b.left > 0 && share < 0.25} />
                      <span className={styles.top2}>
                        <span className="numeric">{t("of_line", { left: qty(b.left, language), n: qty(b.quantity, language), unit })}</span>
                        <span className={styles.subCell}>{[b.costBase !== null ? t("per_unit", { n: unitCost(b.costBase, s.base, language) }) : "",
                          b.expiry && !(b.isExpired && b.left > 0) ? t("expires", { date: short(b.expiry, language) }) : ""].filter(Boolean).join(" · ")}
                          {b.expiry && b.isExpired && b.left > 0 && <span className={styles.expired}>{t("expired_on", { date: short(b.expiry, language) })}</span>}</span>
                      </span>
                    </button>
                  </ListRow>
                );
              })}
            </AnimatePresence>
            {/* 50 at a time: the next 50 as the end scrolls into view, only for a product with more than 50 */}
            {d && s.detailPaging && d.batchTotal > DETAIL_PAGE && <PageEnd t={t} language={language} paging={s.detailPaging.batches} />}
            <div className={styles.sec}>{t("losses")}</div>
            {d && d.movements.length === 0 && <p className={styles.hint}>{t("empty.losses")}</p>}
            <AnimatePresence mode="popLayout" initial={false}>
              {d?.movements.map((m, i) => (
                <ListRow key={m.id} index={i}>
                  {/* a return is cancelled on its invoice, where it was made (owner, 2026-12-19): here it is only history */}
                  <button type="button" className={`${styles.loss} ${m.cancelled ? styles.cancelled : ""}`} data-help="loss"
                    disabled={m.cancelled || !s.can.loss || m.type === "returned_to_supplier"}
                    onClick={(e) => s.open({ kind: "movement", movement: m }, e.currentTarget.getBoundingClientRect())}>
                    <span className={`${styles.badge} ${styles[`kind_${m.type}`] ?? ""}`}>{t(`kind.${m.type}`)}</span>
                    <span className={`numeric ${styles.rowText}`}>{[t("qty_unit", { n: qty(m.quantity, language), unit }),
                      m.cancelled ? t("cancelled") : m.note].filter(Boolean).join(" · ")}</span>
                    <span className={styles.subCell}>{shortDay(m.createdAt, language)}</span>
                  </button>
                </ListRow>
              ))}
            </AnimatePresence>
            {d && s.detailPaging && d.movementTotal > DETAIL_PAGE && <PageEnd t={t} language={language} paging={s.detailPaging.outs} />}
          </>
        )}
      </div>
    </aside>
  );
}
