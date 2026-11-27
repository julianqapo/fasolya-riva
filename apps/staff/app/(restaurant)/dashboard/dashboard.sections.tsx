// apps/staff/app/(restaurant)/dashboard/dashboard.sections.tsx — the Dashboard's cards, one per area of today: sales, the
// tables, the kitchen, app orders, the drawer, what customers owe, what is owed to suppliers, stock run out, and the latest
// changes. Each card shows its own loading or its own reason, and opens its page. Reads only. Props in, callbacks out.
import type { ReactNode } from "react";
import { m } from "motion/react";
import type { LucideIcon } from "lucide-react";
import { ArrowRight, ArrowLeft, Boxes, ChefHat, History, LayoutGrid, ShoppingBag, TrendingUp, Truck, Users, Wallet, RefreshCw } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { formatMoney, formatNumber, formatDateTime, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import type { Currency } from "@fasolya/services/bills";
import type { DashboardState, Part } from "./dashboard.logic.ts";
import styles from "./dashboard.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; rtl: boolean; s: DashboardState; touch: boolean };
const money = (n: number, c: { code: string; decimals: number } | null | undefined, language: Language) => (c ? formatMoney(n, c.code, c.decimals, language) : "—");

/** One card: its icon and title, its big number and a line under it; loading and refusal handled the same everywhere. */
function Card<D>({ t, rtl, part, icon, title, href, s, tone, index, children }: Pick<P, "t" | "rtl" | "s"> & { part: Part<D>; icon: LucideIcon; title: string;
  href: string; tone?: string; index: number; children: (d: D) => ReactNode }) {
  return (
    <m.button type="button" className={`${styles.card} ${tone ?? ""}`} data-help="card" onClick={() => s.go(href)}
      initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: Math.min(index, 8) * 0.035, duration: 0.22 }}>
      <span className={styles.top}>
        <span className={styles.icon}><Icon icon={icon} size={20} /></span>
        <span className={styles.title}>{title}</span>
        <span className={styles.arrow}><Icon icon={rtl ? ArrowLeft : ArrowRight} size={16} /></span>
      </span>
      {part.error ? <span className={styles.refused}>{t(part.error)}</span>
        : part.data === undefined ? <Skeleton height={56} radius={12} /> : <span className={styles.body}>{children(part.data)}</span>}
    </m.button>
  );
}

function Big({ value, line }: { value: ReactNode; line: ReactNode }) {
  return <><strong className={`numeric ${styles.big}`}>{value}</strong><span className={styles.line}>{line}</span></>;
}

export function Cards({ t, language, rtl, s }: Omit<P, "touch">) {
  const base: Currency | undefined = s.sales.data?.base ?? s.floor.data?.base;
  const baseTotals = s.sales.data?.totals.find((x) => x.currency.isBase);
  const c = { t, rtl, s };
  return (
    <div className={styles.grid}>
      <Card {...c} index={0} part={s.sales} icon={TrendingUp} title={t("sales")} href="/reports/" tone={styles.main}>
        {(d) => <Big value={money(d.sales.total, d.base, language)}
          line={t("sales_line", { n: formatNumber(d.sales.bills, language), avg: money(d.sales.bills ? Math.round(d.sales.total / d.sales.bills) : 0, d.base, language) })} />}
      </Card>
      <Card {...c} index={1} part={s.floor} icon={LayoutGrid} title={t("tables")} href="/floor/">
        {(d) => {
          const busy = d.bills.filter((b) => b.idPlace !== null).length;
          const takeaway = d.bills.length - busy;
          const open = d.bills.reduce((n, b) => n + Math.max(0, b.finalTotal - b.paid), 0);
          return <Big value={t("busy_of", { n: formatNumber(busy, language), all: formatNumber(d.places.filter((p) => p.available).length, language) })}
            line={t("tables_line", { n: formatNumber(takeaway, language), open: money(open, d.base, language) })} />;
        }}
      </Card>
      <Card {...c} index={2} part={s.kitchen} icon={ChefHat} title={t("kitchen")} href="/kitchen/">
        {(d) => {
          const oldest = d.reduce((o, l) => Math.min(o, l.createdAt.getTime()), Infinity);
          const wait = Number.isFinite(oldest) ? Math.floor((s.now - oldest) / 60_000) : 0;
          return <Big value={formatNumber(d.reduce((n, l) => n + l.quantity, 0), language)}
            line={d.length ? t("kitchen_line", { n: formatNumber(wait, language) }) : t("kitchen_none")} />;
        }}
      </Card>
      <Card {...c} index={3} part={s.orders} icon={ShoppingBag} title={t("app_orders")} href="/online-orders/" tone={s.orders.data?.orders.length ? styles.alert : ""}>
        {(d) => <Big value={formatNumber(d.orders.length, language)} line={t(d.orders.length ? "app_orders_line" : "app_orders_none")} />}
      </Card>
      <Card {...c} index={4} part={s.sales} icon={Wallet} title={t("drawer")} href="/expenses/">
        {() => <Big value={money(baseTotals?.balance ?? 0, base, language)} line={t("tips_line", { n: money(baseTotals?.tips ?? 0, base, language) })} />}
      </Card>
      <Card {...c} index={5} part={s.sales} icon={Users} title={t("customers_owe")} href="/customers/">
        {() => <Big value={money(baseTotals?.customerDebt ?? 0, base, language)} line={t("customers_line")} />}
      </Card>
      <Card {...c} index={6} part={s.sales} icon={Truck} title={t("you_owe")} href="/suppliers/">
        {() => <Big value={money(baseTotals?.debt ?? 0, base, language)} line={t("suppliers_line")} />}
      </Card>
      <Card {...c} index={7} part={s.stock} icon={Boxes} title={t("stock")} href="/inventory/" tone={s.stock.data?.items.some((i) => i.left <= 0) ? styles.alert : ""}>
        {(d) => {
          const out = d.items.filter((i) => i.isActive && i.left <= 0);
          return <Big value={formatNumber(out.length, language)}
            line={out.length ? out.slice(0, 2).map((i) => pickText(i.name, language)).join(", ") + (out.length > 2 ? "…" : "") : t("stock_none")} />;
        }}
      </Card>
      <Card {...c} index={8} part={s.latest} icon={History} title={t("latest")} href="/logs/">
        {(d) => <Big value={d.length >= 100 ? "100+" : formatNumber(d.length, language)} line={d.length
          ? t("latest_line", { time: formatDateTime(d[0].at, language, Intl.DateTimeFormat().resolvedOptions().timeZone, { timeStyle: "short" }) })
          : t("latest_none")} />}
      </Card>
    </div>
  );
}

export function RefreshButton({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <Button touch={touch} data-help="refresh" onClick={s.refresh}><Icon icon={RefreshCw} />{t("refresh")}</Button>;
}
