// apps/staff/app/(shared)/reports/reports.sections.tsx — the Reports page's parts, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27); each view arranges them: Today, 7 days, This month, This year at the
// end of the top bar; four cards (Sales, Cash on hand, You owe suppliers, Customers owe you), each a small white card with
// its icon and title, one big number and the lines under it; then "At each month's end" as the shared Table (Month, Cash,
// Owed to suppliers, Tips, Customers owe; newest first, 50 at a time, sorted by the heading tapped), on the phone a list.
// Reads only: nothing here changes data. Props in; no data access.
import type { ReactNode } from "react";
import { m } from "motion/react";
import type { LucideIcon } from "lucide-react";
import { CalendarDays, TrendingUp, Truck, TriangleAlert, Users, Wallet } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatMoney, formatNumber, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import type { MonthSnapshot } from "@fasolya/services/reports";
import type { ReportsState } from "./reports.logic.ts";
import styles from "./reports.module.css";
import { retryHelps } from "@fasolya/services/errors";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: ReportsState; touch: boolean };
const money = (n: number, c: Currency, language: Language) => formatMoney(n, c.code, language);

export function PeriodStrip({ t, s }: Pick<P, "t" | "s">) {
  const tiles = (["today", "week", "month", "year"] as const).map((p) => ({ id: p, label: t(`period.${p}`) }));
  return <TileStrip label={t("period.label")} data-help="period" tiles={tiles} selected={s.period} onPick={(id) => s.setPeriod(id as typeof s.period)} />;
}

/** One card: its icon and small title, the big number, and its lines (a label and its value at the reading end). */
function Card({ icon, title, value, lines, index }: { icon: LucideIcon; title: string; value: ReactNode; lines: [string, ReactNode][]; index: number }) {
  return (
    <m.div className={styles.card} initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: index * 0.035, duration: 0.22 }}>
      <span className={styles.cardTitle}><Icon icon={icon} size={14} />{title}</span>
      <strong className={`numeric ${styles.big}`}>{value}</strong>
      {lines.map(([k, v]) => <span key={k} className={styles.line}><span>{k}</span><span className="numeric">{v}</span></span>)}
    </m.div>
  );
}

/** The person may not see reports at all: the page says it once, in its middle, instead of once per part (owner, 2026-12-06:
 *  the refusal showed twice, the second time inside the month-ends' empty card). */
export const refused = (s: P["s"]) => s.loadError !== null && !retryHelps(s.loadError);

/** The four cards: the sales of the period, and the money now (the drawer, what you owe, what you are owed). */
export function Cards({ t, language, s, touch }: P) {
  if (s.loadError) return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
    {retryHelps(s.loadError) && <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button>}</div>;
  if (!s.data) return <div className={styles.cards}>{[0, 1, 2, 3].map((i) => <Skeleton key={i} height={104} radius={12} />)}</div>;
  const { sales, base, totals } = s.data;
  const home = totals.find((x) => x.currency.id === base.id);
  const others = totals.filter((x) => x.currency.id !== base.id);
  const count = (n: number | null) => (n === null ? "—" : formatNumber(n, language));
  return (
    <div className={styles.cards}>
      <Card index={0} icon={TrendingUp} title={t("sales")} value={money(sales.total, base, language)}
        lines={[[t("bills"), formatNumber(sales.bills, language)], [t("discounts"), money(sales.discounts, base, language)]]} />
      <Card index={1} icon={Wallet} title={t("cash_on_hand")} value={money(home?.balance ?? 0, base, language)}
        lines={[[t("of_which_tips"), money(home?.tips ?? 0, base, language)], ...others.map((x): [string, string] => [x.currency.code, money(x.balance, x.currency, language)])]} />
      <Card index={2} icon={Truck} title={t("you_owe_suppliers")} value={money(home?.debt ?? 0, base, language)}
        lines={[[t("suppliers"), count(s.data.suppliersOwed)], ...others.filter((x) => x.debt).map((x): [string, string] => [x.currency.code, money(x.debt, x.currency, language)])]} />
      <Card index={3} icon={Users} title={t("customers_owe_you")} value={money(home?.customerDebt ?? 0, base, language)}
        lines={[[t("customers"), count(s.data.customersOwing)]]} />
    </div>
  );
}

const columns = (t: T): Column[] => [{ id: "month", label: t("col.month"), sortable: true }, { id: "cash", label: t("col.cash"), end: true, sortable: true },
  { id: "debt", label: t("col.debt"), end: true, sortable: true }, { id: "tips", label: t("col.tips"), end: true, sortable: true },
  { id: "customer_debt", label: t("col.customer_debt"), end: true, sortable: true }];
const monthName = (language: Language, iso: string) => new Intl.DateTimeFormat(language === "en" ? "en" : `${language}-IQ`,
  { month: "short", year: "numeric", timeZone: "UTC" }).format(new Date(`${iso}T00:00:00Z`));
// a month-end in another currency than the base names its currency under the month
const monthCell = (language: Language, x: MonthSnapshot) => (
  <><b className={styles.cellName}>{monthName(language, x.month)}</b>{!x.currency.isBase && <div className={styles.subCell}>{x.currency.code}</div>}</>);
const empty = (t: T) => <div className={styles.empty}><Icon icon={CalendarDays} /><p>{t("empty.months")}</p></div>;
function Failed({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.pageError ?? "error.UNKNOWN")}</p>
    {retryHelps(s.pageError) && <Button touch={touch} data-help="retry" onClick={s.retryMonths}>{t("retry")}</Button>}</div>;
}

/** The large screen and the tablet: the month-ends in the shared Table, as designed. */
export function MonthTable({ t, language, s, touch = false }: Omit<P, "touch"> & { touch?: boolean }) {
  if (s.pageError) return <Failed t={t} s={s} touch={touch} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.monthsLoading && s.months.length === 0 && empty(t)}>
      {s.monthsLoading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={5}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.months.map((x) => (
        <tr key={`${x.month}-${x.currency.id}`}>
          <td>{monthCell(language, x)}</td>
          <td className={`numeric ${styles.r}`}>{money(x.balance, x.currency, language)}</td>
          <td className={`numeric ${styles.r}`}>{money(x.debt, x.currency, language)}</td>
          <td className={`numeric ${styles.r}`}>{money(x.tips, x.currency, language)}</td>
          <td className={`numeric ${styles.r}`}>{x.currency.isBase ? money(x.customerDebt, x.currency, language) : "—"}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The phone: the same month-ends as one rounded list, its sort and "12 of 12" above it. */
export function MonthList({ t, language, s }: Omit<P, "touch">) {
  if (s.pageError) return <Failed t={t} s={s} touch />;
  if (!s.monthsLoading && s.months.length === 0) return empty(t);   // nothing to show: the message alone, centred in the page's part (STRICT SCREEN RULES 23)
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.monthsLoading && [0, 1].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        {s.months.map((x) => (
          <div key={`${x.month}-${x.currency.id}`} className={styles.insetRow}>
            <span className={styles.rowText}><span>{monthCell(language, x)}</span>
              <span className={styles.subCell}>{t("col.debt")} {money(x.debt, x.currency, language)}</span></span>
            <b className={`numeric ${styles.amount}`}>{money(x.balance, x.currency, language)}</b>
          </div>
        ))}
      </div>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}
