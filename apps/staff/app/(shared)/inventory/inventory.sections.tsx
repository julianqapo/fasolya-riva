// apps/staff/app/(shared)/inventory/inventory.sections.tsx — the Inventory page's parts, the same in every layout; each
// view arranges them: the filter tiles on the header band, the products with what is left, and the picked product's
// batches (each with Stock out, Correct, Delete) and the losses recorded on them. Every change opens a window
// (inventory.windows.tsx). Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { ArrowLeft, ArrowRight, Ban, Boxes, CalendarClock, ChefHat, FileText, Minus, Package, PackageMinus, Pencil, Plus, Search,
  Trash2, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatDateTime, formatMoney, formatNumber, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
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

/** All, In stock and Out on the header band, each with its count. */
export function FilterStrip({ t, language, s }: Omit<P, "touch">) {
  const tiles = (["all", "in", "out"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="inventory-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

/** The products kept in stock with what is left, a search above them. */
export function StockList({ t, language, s, touch }: P) {
  if (s.loadError) return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
    <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>;
  return (
    <div className={styles.list}>
      <label className={styles.search}><Icon icon={Search} size={18} />
        <Input label={t("search")} touch={touch} value={s.search} onChange={(e) => s.setSearch(e.target.value)} /></label>
      {s.loading && [0, 1, 2, 3].map((i) => <Skeleton key={i} height={64} radius={18} />)}
      {!s.loading && s.shown.length === 0 && <div className={styles.empty}><Icon icon={Boxes} /><p>{t(s.search ? "empty.search" : `empty.${s.filter}`)}</p></div>}
      <AnimatePresence mode="popLayout" initial={false}>
        {s.shown.map((x, i) => (
          <ListRow key={x.id} index={i}>
            <button type="button" className={`${styles.row} ${s.picked === x.id ? styles.rowOn : ""} ${x.isActive ? "" : styles.off}`}
              data-help="stock-item" aria-pressed={s.picked === x.id} onClick={() => s.pick(x.id)}>
              <span className={`${styles.avatar} ${x.left <= 0 ? styles.avatarOut : ""}`}><Icon icon={Package} size={20} /></span>
              <span className={styles.rowText}>
                <span className={styles.name}>{pickText(x.name, language)}</span>
                <span className={styles.meta}>{t(`unit.${x.unit}`)}</span>
              </span>
              <span className={`numeric ${styles.left} ${x.left <= 0 ? styles.leftOut : ""}`}>{qty(x.left, language)}</span>
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

/** The picked product: what is left in all, each batch (oldest units sell first) and the losses recorded. */
export function StockDetail({ t, language, s, touch }: P) {
  const c = s.current;
  if (!c) return <div className={styles.empty}><Icon icon={Boxes} /><p>{t("pick")}</p></div>;
  if (s.detailError) return <div className={styles.empty} role="alert"><p>{t(s.detailError)}</p>
    <Button touch={touch} data-help="retry" onClick={() => s.retryDetail()}>{t("retry")}</Button></div>;
  const d = s.detail;
  const unit = t(`unit.${c.unit}`);
  return (
    <div className={styles.list}>
      <div className={styles.total}><span>{t("left_total", { name: pickText(c.name, language) })}</span>
        <strong className="numeric">{qty(c.left, language)} {unit}</strong></div>
      <h3 className={styles.sub}>{t("batches")}</h3>
      {!d && [0, 1].map((i) => <Skeleton key={i} height={120} radius={20} />)}
      {d?.batches.length === 0 && <p className={styles.hint}>{t("empty.batches")}</p>}
      <AnimatePresence mode="popLayout" initial={false}>
        {d?.batches.map((b, i) => {
          const used = b.quantity > 0 ? Math.min(1, Math.max(0, (b.quantity - b.left) / b.quantity)) : 0;
          return (
            <ListRow key={b.id} index={i}>
              <article className={`${styles.batch} ${b.left <= 0 ? styles.batchEmpty : ""}`}>
                <div className={styles.batchTop}>
                  <span className={styles.chip}><Icon icon={b.source === "purchase" ? FileText : ChefHat} size={14} />
                    {b.source === "purchase" ? t("bought", { n: formatNumber(b.invoiceNumber ?? 0, language) }) : t("made_here")}</span>
                  <span className={styles.meta}>{day(b.createdAt, language)}</span>
                  {b.expiry && <span className={styles.meta}><Icon icon={CalendarClock} size={14} />{t("expires", { date: b.expiry })}</span>}
                </div>
                <div className={styles.batchMid}>
                  <span className={`numeric ${styles.batchLeft}`}>{qty(b.left, language)}</span>
                  <span className={styles.meta}>{t("of", { n: qty(b.quantity, language), unit })}</span>
                  {b.costBase !== null && <span className={`numeric ${styles.cost}`}>{t("per_unit", { n: money(b.costBase, s.base, language) })}</span>}
                </div>
                <span className={styles.bar} aria-hidden><span className={styles.barFill} style={{ transform: `scaleX(${1 - used})` }} /></span>
                <div className={styles.batchActions}>
                  <Button touch={touch} variant="quietDanger" data-help="batch-remove" disabled={b.left < b.quantity}
                    onClick={(e) => s.open({ kind: "remove", batch: b }, e.currentTarget.getBoundingClientRect())}><Icon icon={Trash2} />{t("delete")}</Button>
                  <Button touch={touch} data-help="batch-correct"
                    onClick={(e) => s.open({ kind: "correct", batch: b }, e.currentTarget.getBoundingClientRect())}><Icon icon={Pencil} />{t("correct")}</Button>
                  <Button touch={touch} variant="primary" className={styles.grow} data-help="batch-loss" disabled={b.left <= 0}
                    onClick={(e) => s.open({ kind: "loss", batch: b }, e.currentTarget.getBoundingClientRect())}><Icon icon={PackageMinus} />{t("stock_out")}</Button>
                </div>
              </article>
            </ListRow>
          );
        })}
      </AnimatePresence>
      <h3 className={styles.sub}>{t("losses")}</h3>
      {d && d.movements.filter((m) => !m.isReversal).length === 0 && <p className={styles.hint}>{t("empty.losses")}</p>}
      <AnimatePresence mode="popLayout" initial={false}>
        {d?.movements.filter((m) => !m.isReversal).map((m, i) => (
          <ListRow key={m.id} index={i}>
            <button type="button" className={`${styles.row} ${m.cancelled ? styles.cancelled : ""}`} data-help="loss" disabled={m.cancelled}
              onClick={(e) => s.open({ kind: "movement", movement: m }, e.currentTarget.getBoundingClientRect())}>
              <span className={styles.docIcon}><Icon icon={m.cancelled ? Ban : Minus} size={18} /></span>
              <span className={styles.rowText}>
                <span className={styles.name}>{t(`kind.${m.type}`)}</span>
                <span className={styles.meta}>{m.cancelled ? t("cancelled") : [day(m.createdAt, language), m.note ?? ""].filter(Boolean).join(" · ")}</span>
              </span>
              <span className={`numeric ${styles.amount}`}>−{qty(m.quantity, language)} {unit}</span>
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

/** Made here: a batch made in-house (bought stock comes in on a supplier's invoice). */
export function ProduceButton({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <Button touch={touch} className={styles.grow} data-help="produce" disabled={!s.current}
    onClick={(e) => s.open({ kind: "produce" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} />{t("produce")}</Button>;
}

/** The phone's Back, in the product's title bar. */
export function BackButton({ t, s, rtl }: Pick<P, "t" | "s"> & { rtl: boolean }) {
  return <Button className={styles.titleButton} data-help="back" onClick={s.back}><Icon icon={rtl ? ArrowRight : ArrowLeft} />{t("back")}</Button>;
}
