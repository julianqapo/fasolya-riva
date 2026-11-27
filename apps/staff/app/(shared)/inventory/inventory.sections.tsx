// apps/staff/app/(shared)/inventory/inventory.sections.tsx — the Inventory page's parts, as designed in parked/apple-design/
// (owner, 2026-11-27); each view arranges them: the filter, the search and Made here in the top bar; the products as one
// dense table (large screen) or a rounded list (tablet, phone) with what is left; and the chosen product on the right:
// its batches (a bar of what is left, Stock out, Correct, Delete) and the stock taken out of them. Every change opens a
// window (inventory.windows.tsx). Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { ArrowLeft, ArrowRight, Boxes, ChevronLeft, ChevronRight, Plus, Search, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatDateTime, formatMoney, formatNumber, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import type { StockItem } from "@fasolya/services/inventory";
import { pickText } from "@fasolya/services/text";
import type { InventoryState } from "./inventory.logic.ts";
import styles from "./inventory.module.css";

export type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: InventoryState; touch: boolean };
export const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, c.decimals, language) : "");
/** A quantity with only the decimals it has (2, 2.5, 0.125), up to the 3 the database keeps. */
const places = (n: number) => (Number.isInteger(n) ? 0 : Number.isInteger(n * 10) ? 1 : Number.isInteger(n * 100) ? 2 : 3);
export const qty = (n: number, language: Language) => formatNumber(n, language, places(n));
// shortcut: dates in the device's time zone (the session does not carry the business's yet); upgrade when it does
const day = (d: Date, language: Language) => formatDateTime(d, language, Intl.DateTimeFormat().resolvedOptions().timeZone, { dateStyle: "medium" });

/** All, In stock and Out in the top bar, each with its count. */
export function FilterStrip({ t, language, s }: Omit<P, "touch">) {
  const tiles = (["all", "in", "out"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="inventory-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

/** The search: Apple's grey field (in the top bar on a large screen; under the large title on a tablet and a phone). */
export function SearchField({ t, s, wide = false }: Pick<P, "t" | "s"> & { wide?: boolean }) {
  return (
    <label className={wide ? styles.searchWide : styles.search}><Icon icon={Search} size={15} />
      <input className={styles.searchInput} type="search" placeholder={t("search")} aria-label={t("search")} value={s.search}
        onChange={(e) => s.setSearch(e.target.value)} /></label>
  );
}

/** Made here: a batch made in-house (bought stock comes in on a supplier's invoice). Small in the top bar, or under the thumb. */
export function ProduceButton({ t, s, touch, small = false }: Pick<P, "t" | "s" | "touch"> & { small?: boolean }) {
  return <Button touch={touch} className={small ? styles.small : styles.grow} data-help="produce" disabled={!s.current}
    onClick={(e) => s.open({ kind: "produce" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} />{t("produce")}</Button>;
}

/** Out or Off beside a product, never colour alone. */
function State({ t, x }: { t: T; x: StockItem }) {
  if (x.left <= 0) return <span className={`${styles.badge} ${styles.badgeOut}`}>{t("state.out")}</span>;
  if (!x.isActive) return <span className={styles.badge}>{t("state.off")}</span>;
  return null;
}

function Problem({ t, s, touch }: Omit<P, "language">) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError ?? "")}</p>
    <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>;
}

/** The large screen: every product in one dense table, as in the playground: Product, Unit, Left and its state. */
export function StockTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Problem t={t} s={s} touch={false} />;
  return (
    <div className={styles.tableWrap}>
      <table className={styles.table}>
        <thead><tr><th>{t("col.product")}</th><th>{t("col.unit")}</th><th className={styles.r}>{t("col.left")}</th><th /></tr></thead>
        <tbody>
          {s.loading && [0, 1, 2, 3].map((i) => <tr key={i}><td colSpan={4}><Skeleton height={20} radius={6} /></td></tr>)}
          {s.shown.map((x) => (
            <tr key={x.id} className={`${s.picked === x.id ? styles.sel : ""} ${x.isActive ? "" : styles.off}`} data-help="stock-item"
              aria-selected={s.picked === x.id} tabIndex={0} onClick={() => s.pick(x.id)}
              onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(x.id); } }}>
              <td><b>{pickText(x.name, language)}</b></td>
              <td className={styles.subCell}>{t(`unit.${x.unit}`)}</td>
              <td className={`numeric ${styles.r}`}>{qty(x.left, language)}</td>
              <td className={styles.r}><State t={t} x={x} /></td>
            </tr>
          ))}
        </tbody>
      </table>
      {!s.loading && s.shown.length === 0 && <div className={styles.empty}><Icon icon={Boxes} /><p>{t(s.search ? "empty.search" : `empty.${s.filter}`)}</p></div>}
    </div>
  );
}

/** The tablet and the phone: the products in one rounded white list on the page's grey; the chosen one (tablet) filled. */
export function StockList({ t, language, s, touch, rtl, chosen = true }: P & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Problem t={t} s={s} touch={touch} />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  return (
    <div className={styles.inset}>
      {s.loading && [0, 1, 2, 3].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
      {!s.loading && s.shown.length === 0 && <div className={styles.empty}><Icon icon={Boxes} /><p>{t(s.search ? "empty.search" : `empty.${s.filter}`)}</p></div>}
      <AnimatePresence mode="popLayout" initial={false}>
        {s.shown.map((x, i) => (
          <ListRow key={x.id} index={i}>
            <button type="button" className={`${styles.insetRow} ${chosen && s.picked === x.id ? styles.sel : ""} ${x.isActive ? "" : styles.off}`}
              data-help="stock-item" aria-pressed={chosen ? s.picked === x.id : undefined} onClick={() => s.pick(x.id)}>
              <span className={styles.rowText}><span>{pickText(x.name, language)}</span><span className={styles.subCell}>{t(`unit.${x.unit}`)}</span></span>
              <State t={t} x={x} />
              <span className="numeric">{qty(x.left, language)}</span>
              <span className={styles.chev}><Icon icon={Next} size={16} /></span>
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

/** The chosen product: its heading, its batches (newest first) and the stock taken out of them. */
export function StockDetail({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const c = s.current;
  if (!c) return <aside className={styles.detail}><div className={styles.empty}><Icon icon={Boxes} /><p>{t("pick")}</p></div></aside>;
  const d = s.detail;
  const unit = t(`unit.${c.unit}`);
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <button type="button" className={styles.back} data-help="back" onClick={s.back}>
          <Icon icon={back.rtl ? ArrowRight : ArrowLeft} size={16} />{t("back")}</button>}
        <span className={styles.headSub}>{t("kept_in", { unit })}</span>
        <b className={styles.headTitle}>{pickText(c.name, language)}</b>
        <span className={`numeric ${styles.headLine}`}>{t("left_line", { n: qty(c.left, language), unit })}</span>
      </div>
      <div className={styles.lines}>
        {s.detailError ? (
          <div className={styles.empty} role="alert"><p>{t(s.detailError)}</p>
            <Button touch={touch} data-help="retry" onClick={() => s.retryDetail()}>{t("retry")}</Button></div>
        ) : (
          <>
            <div className={styles.sec}>{t("batches")}</div>
            {!d && [0, 1].map((i) => <div key={i} className={styles.batch}><Skeleton height={44} radius={6} /></div>)}
            {d?.batches.length === 0 && <p className={styles.hint}>{t("empty.batches")}</p>}
            <AnimatePresence mode="popLayout" initial={false}>
              {d?.batches.map((b, i) => {
                const share = b.quantity > 0 ? Math.min(1, Math.max(0, b.left / b.quantity)) : 0;
                return (
                  <ListRow key={b.id} index={i}>
                    <div className={`${styles.batch} ${b.left <= 0 ? styles.batchEmpty : ""}`}>
                      <div className={styles.top2}>
                        <b>{b.source === "purchase" ? t("bought", { n: formatNumber(b.invoiceNumber ?? 0, language) }) : t("made_here")}</b>
                        <span className={styles.subCell}>{day(b.createdAt, language)}</span>
                      </div>
                      <span className={`${styles.bar} ${share < 0.25 ? styles.barLow : ""}`} aria-hidden><i style={{ transform: `scaleX(${share})` }} /></span>
                      <div className={styles.top2}>
                        <span className="numeric">{t("of_line", { left: qty(b.left, language), n: qty(b.quantity, language), unit })}</span>
                        <span className={styles.subCell}>{[b.costBase !== null ? t("per_unit", { n: money(b.costBase, s.base, language) }) : "",
                          b.expiry ? t("expires", { date: b.expiry }) : ""].filter(Boolean).join(" · ")}</span>
                      </div>
                      <div className={styles.batchActions}>
                        <button type="button" className={styles.link} data-help="batch-loss" disabled={b.left <= 0}
                          onClick={(e) => s.open({ kind: "loss", batch: b }, e.currentTarget.getBoundingClientRect())}>{t("stock_out")}</button>
                        <button type="button" className={styles.link} data-help="batch-correct"
                          onClick={(e) => s.open({ kind: "correct", batch: b }, e.currentTarget.getBoundingClientRect())}>{t("correct")}</button>
                        <button type="button" className={`${styles.link} ${styles.linkDanger}`} data-help="batch-remove" disabled={b.left < b.quantity}
                          onClick={(e) => s.open({ kind: "remove", batch: b }, e.currentTarget.getBoundingClientRect())}>{t("delete")}</button>
                      </div>
                    </div>
                  </ListRow>
                );
              })}
            </AnimatePresence>
            <div className={styles.sec}>{t("losses")}</div>
            {d && d.movements.filter((m) => !m.isReversal).length === 0 && <p className={styles.hint}>{t("empty.losses")}</p>}
            <AnimatePresence mode="popLayout" initial={false}>
              {d?.movements.filter((m) => !m.isReversal).map((m, i) => (
                <ListRow key={m.id} index={i}>
                  <button type="button" className={`${styles.loss} ${m.cancelled ? styles.cancelled : ""}`} data-help="loss" disabled={m.cancelled}
                    onClick={(e) => s.open({ kind: "movement", movement: m }, e.currentTarget.getBoundingClientRect())}>
                    <span className={`${styles.badge} ${styles[`kind_${m.type}`] ?? ""}`}>{t(`kind.${m.type}`)}</span>
                    <span className={styles.rowText}><span className="numeric">{qty(m.quantity, language)} {unit}</span>
                      <span className={styles.subCell}>{m.cancelled ? t("cancelled") : m.note ?? ""}</span></span>
                    <span className={styles.subCell}>{day(m.createdAt, language)}</span>
                  </button>
                </ListRow>
              ))}
            </AnimatePresence>
          </>
        )}
      </div>
    </aside>
  );
}
