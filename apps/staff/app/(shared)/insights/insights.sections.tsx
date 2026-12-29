// apps/staff/app/(shared)/insights/insights.sections.tsx — the Insights page's parts (0355); each view arranges them. The
// tabs (Forecast, Suppliers, Waste, Profit, Busy hours) and, for the tabs that count a period, the period sit in the top
// bar; under it each tab has its small white cards (one big number each), then its table: the shared Table on a large
// screen and a tablet (sorted by the heading tapped, 50 at a time, "50 of 312"), a list with its sort on the phone. Busy
// hours is a grid of the week's days by hour, darker where the business is busier on an average day.
// Reads only: nothing here changes data. Props in; no data access.
import { Fragment, type ReactNode } from "react";
import { m } from "motion/react";
import type { LucideIcon } from "lucide-react";
import { CalendarClock, Clock, Coins, PackageX, ShoppingCart, Sparkles, TrendingUp, TriangleAlert, Truck, Wallet } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatDateTime, formatMoney, formatNumber, formatPercent, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import { retryHelps } from "@fasolya/services/errors";
import type { ForecastRow, ProfitRow, ShoppingList, SupplierRow, WasteRow } from "@fasolya/services/insights";
import { hasPeriod, isTable, TABS, type InsightsState, type Tab } from "./insights.logic.ts";
import styles from "./insights.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: InsightsState; touch: boolean };

const oneDecimal = (v: number, language: Language) => {
  const r = Math.round(v * 10) / 10;
  return formatNumber(r, language, Number.isInteger(r) ? 0 : 1);
};
const money = (n: number, s: InsightsState, language: Language) => (s.currency ? formatMoney(n, s.currency, language) : formatNumber(n, language));
const qty = (n: number | null, unit: string, t: T, language: Language) =>
  (n === null ? t("none") : t("qty", { n: oneDecimal(n, language), unit: t(`unit.${unit}`) }));
const pct = (n: number, language: Language) => formatPercent(n, language);
const day = (iso: string, language: Language) => formatDateTime(new Date(`${iso.slice(0, 10)}T00:00:00Z`), language, "UTC", { day: "numeric", month: "short" });

/** The 6 Insights tabs: alone at the end of the desktop/tablet top bar so it stays one crisp row. */
export function TabStrip({ t, s }: Pick<P, "t" | "s">) {
  const tabs = TABS.map((x) => ({ id: x, label: t(`tab.${x}`) }));
  return <TileStrip label={t("tab.label")} data-help="tab" tiles={tabs} selected={s.tab} onPick={(id) => s.setTab(id as Tab)} />;
}

/** The active tab's own period, supplier filter, or day range: sits above the cards on desktop/tablet, or under the tabs on phone. */
export function SubStrip({ t, s }: Pick<P, "t" | "s">) {
  const periods = (["today", "week", "month", "year"] as const).map((p) => ({ id: p, label: t(`period.${p}`) }));
  if (hasPeriod(s.tab)) return <TileStrip label={t("period.label")} data-help="period" tiles={periods} selected={s.period} onPick={(id) => s.setPeriod(id as typeof s.period)} />;
  if (s.tab === "suppliers") return <TileStrip label={t("filter.label")} data-help="supplier-filter"
    tiles={(["all", "cheaper", "raised"] as const).map((f) => ({ id: f, label: t(`filter.${f}`) }))} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
  if (s.tab === "shopping") return <TileStrip label={t("days.label")} data-help="days"
    tiles={(["7", "30"] as const).map((d) => ({ id: d, label: t(`days.for.${d}`) }))} selected={String(s.days)} onPick={(id) => s.setDays(id === "30" ? 30 : 7)} />;
  return null;
}

/** Both strips together (used on the phone under the large title). */
export function Band({ t, s, end = false }: Pick<P, "t" | "s"> & { end?: boolean }) {
  const main = <TabStrip key="tab" t={t} s={s} />;
  const sub = <Fragment key="sub"><SubStrip t={t} s={s} /></Fragment>;
  return <div className={`${styles.band} ${end ? styles.bandEnd : ""}`}>{end ? [sub, main] : [main, sub]}</div>;
}

/** One card: its icon and small title, the big number, and its lines (a label and its value at the reading end). */
function Card({ icon, title, value, lines = [], index }: { icon: LucideIcon; title: string; value: ReactNode; lines?: [string, ReactNode][]; index: number }) {
  return (
    <m.div className={styles.card} initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: index * 0.035, duration: 0.22 }}>
      <span className={styles.cardTitle}><Icon icon={icon} size={14} />{title}</span>
      <strong className={`numeric ${styles.big}`}>{value}</strong>
      {lines.map(([k, v]) => <span key={k} className={styles.line}><span>{k}</span><span className="numeric">{v}</span></span>)}
    </m.div>
  );
}

/** Nothing to show, it could not load, or the person may not see Insights: the one message, centred in its part. */
export function Message({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  if (s.loadError) return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
    {retryHelps(s.loadError) && <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button>}</div>;
  return <div className={styles.empty}><Icon icon={Sparkles} /><p>{t(`empty.${s.tab}${s.tab === "suppliers" && s.filter !== "all" ? `.${s.filter}` : ""}`)}</p></div>;
}
export const refused = (s: InsightsState) => s.loadError !== null && !retryHelps(s.loadError);

/** The tab's cards: what the owner should know first. */
export function Cards({ t, language, s }: P) {
  if (s.loading) return <div className={styles.cards}>{[0, 1, 2].map((i) => <Skeleton key={i} height={96} radius={12} />)}</div>;
  if (s.loadError) return null;
  const n = (x: number) => formatNumber(x, language);
  if (s.forecast) {
    const f = s.forecast;
    const occ = f.occasions.length ? f.occasions.map((o) => `${t(`occasion.${o.name}`)} ${day(o.starts, language)}`).join(" · ") : t("occasions.none");
    return <div className={styles.cards}>
      <Card index={0} icon={CalendarClock} title={t("card.occasions")} value={<span className={styles.occasions}>{occ}</span>} />
      <Card index={1} icon={Sparkles} title={t("card.forecasts")} value={n(f.counts.good + f.counts.rough)}
        lines={[[t("confidence.good"), n(f.counts.good)], [t("confidence.rough"), n(f.counts.rough)], [t("confidence.none"), n(f.counts.none)]]} />
    </div>;
  }
  if (s.suppliers) {
    const x = s.suppliers;
    return <div className={styles.cards}>
      <Card index={0} icon={Coins} title={t("card.could_save")} value={money(x.savingMonth, s, language)} />
      <Card index={1} icon={Truck} title={t("card.products")} value={n(x.counts.all)}
        lines={[[t("filter.cheaper"), n(x.counts.cheaper)], [t("filter.raised"), n(x.counts.raised)]]} />
    </div>;
  }
  if (s.waste) {
    const w = s.waste;
    return <div className={styles.cards}>
      <Card index={0} icon={PackageX} title={t("card.waste")} value={money(w.cost, s, language)} lines={[[t("card.products"), n(w.total)]]} />
      <Card index={1} icon={TriangleAlert} title={t("col.damaged")} value={money(w.damagedCost, s, language)} />
      <Card index={2} icon={CalendarClock} title={t("col.expired")} value={money(w.expiredCost, s, language)} />
    </div>;
  }
  if (s.profit) {
    const p = s.profit;
    return <div className={styles.cards}>
      <Card index={0} icon={TrendingUp} title={t("col.profit")} value={money(p.profit, s, language)}
        lines={[[t("col.margin"), p.sales > 0 ? pct(p.profit / p.sales, language) : t("none")]]} />
      <Card index={1} icon={Wallet} title={t("col.sales")} value={money(p.sales, s, language)} lines={[[t("col.cost"), money(p.cost, s, language)]]} />
    </div>;
  }
  if (s.shopping) {
    const x = s.shopping;
    return <div className={styles.cards}>
      <Card index={0} icon={ShoppingCart} title={t("card.order_total")} value={money(x.total, s, language)} lines={[[t("card.suppliers"), n(x.suppliers.length)]]} />
      <Card index={1} icon={Truck} title={t("card.products")} value={n(x.suppliers.reduce((k, g) => k + g.lines.length, 0) + x.unassigned.length)}
        lines={[[t("card.no_supplier"), n(x.unassigned.length)]]} />
    </div>;
  }
  if (s.busy) {
    const b = s.busy;
    const best = [...b.cells].sort((a, c) => c.bills / (b.weekdays[c.weekday] || 1) - a.bills / (b.weekdays[a.weekday] || 1))[0];
    return <div className={styles.cards}>
      <Card index={0} icon={Clock} title={t("card.busiest")} value={best ? `${t(`weekday.${best.weekday}`)} ${hourLabel(best.hour, language)}` : t("none")}
        lines={best ? [[t("card.busiest.line"), oneDecimal(best.bills / (b.weekdays[best.weekday] || 1), language)]] : []} />
      <Card index={1} icon={Wallet} title={t("col.sales")} value={money(b.sales, s, language)} lines={[[t("card.bills"), n(b.bills)]]} />
    </div>;
  }
  return null;
}

const name = (x: { name: Parameters<typeof pickText>[0] }, language: Language) => pickText(x.name, language);

// ---------------------------------------------------------------- the columns of each table
const cols = (t: T): Record<"forecast" | "suppliers" | "waste" | "profit", Column[]> => ({
  forecast: [{ id: "name", label: t("col.product"), sortable: true }, { id: "left", label: t("col.left"), end: true, sortable: true },
    { id: "week", label: t("col.week"), end: true, sortable: true }, { id: "month", label: t("col.month"), end: true, sortable: true },
    { id: "buy_week", label: t("col.buy_week"), end: true, sortable: true }, { id: "buy_month", label: t("col.buy_month"), end: true, sortable: true },
    { id: "days_left", label: t("col.days_left"), end: true, sortable: true }, { id: "expiring", label: t("col.expiring"), end: true, sortable: true }],
  suppliers: [{ id: "name", label: t("col.product"), sortable: true }, { id: "last", label: t("col.last"), end: true, sortable: true },
    { id: "cheapest", label: t("col.cheapest"), end: true, sortable: true }, { id: "saving", label: t("col.saving"), end: true, sortable: true },
    { id: "saving_month", label: t("col.saving_month"), end: true, sortable: true }, { id: "rise", label: t("col.rise"), end: true, sortable: true }],
  waste: [{ id: "name", label: t("col.product"), sortable: true }, { id: "damaged", label: t("col.damaged"), end: true, sortable: true },
    { id: "expired", label: t("col.expired"), end: true, sortable: true }, { id: "quantity", label: t("col.quantity"), end: true, sortable: true },
    { id: "cost", label: t("col.cost"), end: true, sortable: true }],
  profit: [{ id: "name", label: t("col.product"), sortable: true }, { id: "quantity", label: t("col.sold"), end: true, sortable: true },
    { id: "sales", label: t("col.sales"), end: true, sortable: true }, { id: "profit", label: t("col.profit"), end: true, sortable: true },
    { id: "margin", label: t("col.margin"), end: true, sortable: true }],
});

function Confidence({ t, r }: { t: T; r: ForecastRow }) {
  return r.confidence === "good" ? null : <div className={r.confidence === "none" ? styles.subMuted : styles.sub}>{t(`confidence.${r.confidence}`)}</div>;
}
const priceCell = (p: SupplierRow["last"], s: InsightsState, language: Language, t: T) =>
  (p ? <><span className="numeric">{money(p.price, s, language)}</span><div className={styles.sub}>{p.supplier}</div></> : t("none"));
const riseCell = (r: SupplierRow["rise"], s: InsightsState, language: Language, t: T) =>
  (r ? <><b className={`numeric ${styles.rise}`}><bdi dir="ltr">+{pct(r.percent, language)}</bdi></b>
    <div className={styles.sub}>{t("rise.line", { supplier: r.supplier, before: money(r.before, s, language), now: money(r.price, s, language) })}</div></> : <span className={styles.subMuted}>{t("rise.none")}</span>);

function Cells({ t, language, s, tab, r }: { t: T; language: Language; s: InsightsState; tab: "forecast" | "suppliers" | "waste" | "profit"; r: ForecastRow | SupplierRow | WasteRow | ProfitRow }): ReactNode {
  const R = styles.r;
  if (tab === "forecast") { const x = r as ForecastRow; return <>
    <td><b className={styles.cellName}>{name(x, language)}</b><Confidence t={t} r={x} /></td>
    <td className={`numeric ${R}`}>{qty(x.left, x.unit, t, language)}</td>
    <td className={`numeric ${R}`}>{qty(x.week, x.unit, t, language)}</td>
    <td className={`numeric ${R}`}>{qty(x.month, x.unit, t, language)}</td>
    <td className={`numeric ${R}`}>{x.buyWeek ? <b className={styles.buy}>{qty(x.buyWeek, x.unit, t, language)}</b> : x.buyWeek === 0 ? t("enough") : t("none")}</td>
    <td className={`numeric ${R}`}>{x.buyMonth ? qty(x.buyMonth, x.unit, t, language) : x.buyMonth === 0 ? t("enough") : t("none")}</td>
    <td className={`numeric ${R}`}>{x.daysLeft === null ? t("none") : t("days", { n: formatNumber(x.daysLeft, language) })}</td>
    <td className={R}>{x.expiring ? <><b className={`numeric ${styles.rise}`}>{qty(x.expiring, x.unit, t, language)}</b>
      {x.nextExpiry && <div className={styles.sub}>{t("expires", { day: day(x.nextExpiry, language) })}</div>}</> : t("none")}</td>
  </>; }
  if (tab === "suppliers") { const x = r as SupplierRow; return <>
    <td><b className={styles.cellName}>{name(x, language)}</b><div className={styles.subMuted}>{t("per_unit", { unit: t(`unit.${x.unit}`) })}</div></td>
    <td className={R}>{priceCell(x.last, s, language, t)}</td>
    <td className={R}>{priceCell(x.cheapest, s, language, t)}</td>
    <td className={`numeric ${R}`}>{x.saving > 0 ? <b className={styles.buy}>{money(x.saving, s, language)}</b> : t("best_already")}</td>
    <td className={`numeric ${R}`}>{x.savingMonth > 0 ? money(x.savingMonth, s, language) : t("none")}</td>
    <td className={R}>{riseCell(x.rise, s, language, t)}</td>
  </>; }
  if (tab === "waste") { const x = r as WasteRow; return <>
    <td><b className={styles.cellName}>{name(x, language)}</b></td>
    <td className={`numeric ${R}`}>{qty(x.damaged, x.unit, t, language)}</td>
    <td className={`numeric ${R}`}>{qty(x.expired, x.unit, t, language)}</td>
    <td className={`numeric ${R}`}>{qty(x.quantity, x.unit, t, language)}</td>
    <td className={`numeric ${R}`}><b>{money(x.cost, s, language)}</b></td>
  </>; }
  const x = r as ProfitRow; return <>
    <td><b className={styles.cellName}>{name(x, language)}</b></td>
    <td className={`numeric ${R}`}>{qty(x.quantity, x.unit, t, language)}</td>
    <td className={`numeric ${R}`}>{money(x.sales, s, language)}</td>
    <td className={`numeric ${R}`}><b>{money(x.profit, s, language)}</b></td>
    <td className={`numeric ${R}`}>{x.margin === null ? t("none") : pct(x.margin, language)}</td>
  </>;
}

const rowsOf = (s: InsightsState) => (s.forecast ?? s.suppliers ?? s.waste ?? s.profit)?.rows ?? [];

/** The large screen and the tablet: the tab's table, or the busy-hours grid. */
export function TableArea({ t, language, s, touch = false }: Omit<P, "touch"> & { touch?: boolean }) {
  if (s.tab === "busy") return <BusyGrid t={t} language={language} s={s} touch={touch} />;
  if (s.tab === "shopping") return <Shopping t={t} language={language} s={s} touch={touch} />;
  const tab = s.tab;
  if (!isTable(tab)) return null;
  const rows = rowsOf(s);
  if (s.loadError || (!s.loading && rows.length === 0)) return <Message t={t} s={s} touch={touch} />;
  const columns = cols(t)[tab];
  return (
    <Table t={t} language={language} columns={columns} sort={s.sort!} onSort={s.setSort} paging={s.paging} empty={false}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={columns.length}><Skeleton height={20} radius={6} /></td></tr>)}
      {rows.map((r) => <tr key={r.id}><Cells t={t} language={language} s={s} tab={tab} r={r} /></tr>)}
    </Table>
  );
}

/** The phone: the same rows as one rounded list, its sort and "12 of 40" above it; the main number at the reading end. */
export function ListArea({ t, language, s }: Omit<P, "touch">) {
  if (s.tab === "busy") return <BusyGrid t={t} language={language} s={s} touch />;
  if (s.tab === "shopping") return <Shopping t={t} language={language} s={s} touch />;
  const tab = s.tab;
  if (!isTable(tab)) return null;
  const rows = rowsOf(s);
  if (s.loadError || (!s.loading && rows.length === 0)) return <Message t={t} s={s} touch />;
  const line = (r: (typeof rows)[number]): [string, ReactNode] => {
    if (tab === "forecast") { const x = r as ForecastRow; return [x.buyWeek ? t("list.buy", { n: qty(x.buyWeek, x.unit, t, language) })
      : t("list.week", { n: qty(x.week, x.unit, t, language) }), qty(x.left, x.unit, t, language)]; }
    if (tab === "suppliers") { const x = r as SupplierRow; return [x.cheapest ? t("list.cheapest", { supplier: x.cheapest.supplier }) : t("none"),
      x.saving > 0 ? <bdi dir="ltr">{`−${money(x.saving, s, language)}`}</bdi> : x.rise ? <bdi dir="ltr">{`+${pct(x.rise.percent, language)}`}</bdi> : t("best_already")]; }
    if (tab === "waste") { const x = r as WasteRow; return [qty(x.quantity, x.unit, t, language), money(x.cost, s, language)]; }
    const x = r as ProfitRow; return [t("list.sold", { n: qty(x.quantity, x.unit, t, language) }), money(x.profit, s, language)];
  };
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={cols(t)[tab]} sort={s.sort!} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.loading && [0, 1].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        {rows.map((r) => { const [sub, end] = line(r); return (
          <div key={r.id} className={styles.insetRow}>
            <span className={styles.rowText}><b className={styles.cellName}>{name(r, language)}</b>
              <span className={styles.sub}>{sub}</span>
              {tab === "forecast" && <Confidence t={t} r={r as ForecastRow} />}</span>
            <b className={`numeric ${styles.amount}`}>{end}</b>
          </div>); })}
      </div>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

const hourLabel = (h: number, language: Language) => formatDateTime(new Date(Date.UTC(2026, 0, 5, h)), language, "UTC", { hour: "numeric" });

/** The week by hour: each cell is the bills of an average such day in that hour, darker where busier. Only the hours the
 *  business had a bill in are drawn, so a café open 8 to 16 is not 24 columns of empty cells. */
export function BusyGrid({ t, language, s, touch = false }: Omit<P, "touch"> & { touch?: boolean }) {
  if (s.loadError) return <Message t={t} s={s} touch={touch} />;
  if (!s.busy) return <Skeleton height={220} radius={12} />;
  const b = s.busy;
  if (b.cells.length === 0) return <Message t={t} s={s} touch={touch} />;
  const hours = b.cells.map((c) => c.hour);
  const from = Math.min(...hours), to = Math.max(...hours);
  const span = Array.from({ length: to - from + 1 }, (_, i) => from + i);
  const avg = (w: number, h: number) => { const c = b.cells.find((x) => x.weekday === w && x.hour === h); return c ? c.bills / (b.weekdays[w] || 1) : 0; };
  const top = Math.max(...b.cells.map((c) => c.bills / (b.weekdays[c.weekday] || 1)));
  return (
    <div className={styles.grid} style={{ gridTemplateColumns: `auto repeat(${span.length}, minmax(24px, 1fr))` }} role="table" aria-label={t("tab.busy")}>
      <span />
      {span.map((h) => <span key={h} className={styles.hour} role="columnheader">{hourLabel(h, language)}</span>)}
      {[1, 2, 3, 4, 5, 6, 7].map((w) => <div key={w} className={styles.gridRow} role="row">
        <span className={styles.weekday} role="rowheader">{t(`weekday.${w}`)}</span>
        {span.map((h) => { const v = avg(w, h); return (
          <span key={h} role="cell" className={styles.cell} style={{ opacity: v ? 0.18 + 0.82 * (v / top) : 1 }} data-empty={v ? undefined : ""}
            title={t("busy.cell", { day: t(`weekday.${w}`), hour: hourLabel(h, language), n: oneDecimal(v, language) })} />); })}
      </div>)}
    </div>
  );
}

/** The shopping list: one group per supplier (its name and the order's total on its title line), each line the product,
 *  how many and at what price, at the end its total; products with no supplier price last, to buy wherever the owner
 *  chooses. The same on every device: the groups scroll inside their part. */
export function Shopping({ t, language, s, touch }: P) {
  if (s.loadError) return <Message t={t} s={s} touch={touch} />;
  if (!s.shopping) return <Skeleton height={180} radius={12} />;
  const x: ShoppingList = s.shopping;
  if (x.suppliers.length === 0 && x.unassigned.length === 0) return <Message t={t} s={s} touch={touch} />;
  return (
    <div className={styles.groups}>
      {x.suppliers.map((g) => (
        <section key={g.idSupplier} className={styles.group}>
          <div className={styles.groupHead}><b>{g.supplier}</b><b className="numeric">{money(g.total, s, language)}</b></div>
          <div className={styles.inset}>
            {g.lines.map((l) => (
              <div key={l.id} className={styles.insetRow}>
                <span className={styles.rowText}><b className={styles.cellName}>{name(l, language)}</b>
                  <span className={styles.sub}>{t("shop.line", { n: qty(l.quantity, l.unit, t, language), price: money(l.price, s, language) })}</span></span>
                <b className={`numeric ${styles.amount}`}>{money(l.total, s, language)}</b>
              </div>))}
          </div>
        </section>))}
      {x.unassigned.length > 0 && (
        <section className={styles.group}>
          <div className={styles.groupHead}><b>{t("shop.no_supplier")}</b></div>
          <div className={styles.inset}>
            {x.unassigned.map((u) => (
              <div key={u.id} className={styles.insetRow}>
                <span className={styles.rowText}><b className={styles.cellName}>{name(u, language)}</b></span>
                <b className={`numeric ${styles.amount}`}>{qty(u.quantity, u.unit, t, language)}</b>
              </div>))}
          </div>
        </section>)}
    </div>
  );
}
