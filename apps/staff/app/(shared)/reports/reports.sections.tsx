// apps/staff/app/(shared)/reports/reports.sections.tsx — the Reports page's parts, the same in every layout: the period
// tiles on the header band, the sales (bills, total, average, discounts), the money now per currency (cash, tips, owed to
// suppliers, owed by customers) and the month-ends. Reads only: nothing here changes data. Props in; no data access.
import { CalendarDays, HandCoins, Receipt, TrendingUp, Truck, TriangleAlert, Users, Wallet } from "lucide-react";
import type { LucideIcon } from "lucide-react";
import { AnimatedNumber } from "@fasolya/ui/components/AnimatedNumber";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatMoney, formatNumber, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import type { ReportsState } from "./reports.logic.ts";
import styles from "./reports.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: ReportsState; touch: boolean };
const money = (n: number, c: Currency, language: Language) => formatMoney(n, c.code, c.decimals, language);

export function PeriodStrip({ t, s }: Omit<P, "touch" | "language">) {
  const tiles = (["today", "week", "month", "year"] as const).map((p) => ({ id: p, label: t(`period.${p}`) }));
  return <TileStrip label={t("period.label")} data-help="period" tiles={tiles} selected={s.period} onPick={(id) => s.setPeriod(id as typeof s.period)} />;
}

function Stat({ icon, label, value, tone }: { icon: LucideIcon; label: string; value: React.ReactNode; tone?: string }) {
  return (
    <div className={`${styles.stat} ${tone ?? ""}`}>
      <span className={styles.statLabel}><Icon icon={icon} size={16} />{label}</span>
      <strong className={`numeric ${styles.statValue}`}>{value}</strong>
    </div>
  );
}

export function SalesPart({ t, language, s, touch }: P) {
  if (s.loadError) return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
    <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>;
  if (!s.data) return <div className={styles.stats}>{[0, 1, 2, 3].map((i) => <Skeleton key={i} height={96} radius={20} />)}</div>;
  const { sales, base } = s.data;
  return (
    <div className={styles.stats}>
      <Stat icon={TrendingUp} label={t("sales")} tone={styles.main} value={<AnimatedNumber value={sales.total} format={(n) => money(n, base, language)} />} />
      <Stat icon={Receipt} label={t("bills")} value={<AnimatedNumber value={sales.bills} format={(n) => formatNumber(n, language)} />} />
      <Stat icon={CalendarDays} label={t("average")} value={money(sales.bills ? Math.round(sales.total / sales.bills) : 0, base, language)} />
      <Stat icon={HandCoins} label={t("discounts")} value={money(sales.discounts, base, language)} />
    </div>
  );
}

export function MoneyPart({ t, language, s }: Omit<P, "touch">) {
  if (!s.data) return s.loadError ? null : <div className={styles.list}>{[0, 1].map((i) => <Skeleton key={i} height={120} radius={20} />)}</div>;
  return (
    <div className={styles.list}>
      {s.data.totals.map((x) => (
        <article key={x.currency.id} className={styles.card}>
          <h3 className={styles.cardTitle}>{x.currency.code}</h3>
          <div className={styles.rows}>
            <span className={styles.row}><Icon icon={Wallet} size={16} />{t("cash")}<strong className="numeric">{money(x.balance, x.currency, language)}</strong></span>
            <span className={styles.row}><Icon icon={HandCoins} size={16} />{t("tips")}<strong className="numeric">{money(x.tips, x.currency, language)}</strong></span>
            <span className={styles.row}><Icon icon={Truck} size={16} />{t("owed_to_suppliers")}<strong className="numeric">{money(x.debt, x.currency, language)}</strong></span>
            <span className={styles.row}><Icon icon={Users} size={16} />{t("owed_by_customers")}<strong className="numeric">{money(x.customerDebt, x.currency, language)}</strong></span>
          </div>
        </article>
      ))}
    </div>
  );
}

export function MonthsPart({ t, language, s }: Omit<P, "touch">) {
  if (!s.data) return s.loadError ? null : <div className={styles.list}>{[0, 1, 2].map((i) => <Skeleton key={i} height={64} radius={18} />)}</div>;
  if (s.data.months.length === 0) return <div className={styles.empty}><Icon icon={CalendarDays} /><p>{t("empty.months")}</p></div>;
  const month = (iso: string) => new Intl.DateTimeFormat(language === "en" ? "en" : `${language}-IQ`, { month: "long", year: "numeric", timeZone: "UTC" })
    .format(new Date(`${iso}T00:00:00Z`));
  return (
    <div className={styles.list}>
      {s.data.months.map((m) => (
        <div key={`${m.month}-${m.currency.id}`} className={styles.monthRow}>
          <span className={styles.monthName}>{month(m.month)} · {m.currency.code}</span>
          <span className={styles.meta}>{t("cash")} <strong className="numeric">{money(m.balance, m.currency, language)}</strong></span>
          <span className={styles.meta}>{t("owed_to_suppliers")} <strong className="numeric">{money(m.debt, m.currency, language)}</strong></span>
          <span className={styles.meta}>{t("owed_by_customers")} <strong className="numeric">{money(m.customerDebt, m.currency, language)}</strong></span>
        </div>
      ))}
    </div>
  );
}
