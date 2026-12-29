// apps/staff/app/(restaurant)/dashboard/dashboard.sections.tsx — the Dashboard's cards, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27): sales today, what you owe suppliers, what customers owe you, the Floor, the Kitchen, and online orders, each a
// small white card with its icon and title, one big number and two lines under it; and the latest changes across the
// width. Each card shows its own loading or its own reason, and opens its page. Reads only. Props in, callbacks out.
import { businessZone } from "@fasolya/services/zone";
import type { ReactNode } from "react";
import { m } from "motion/react";
import type { LucideIcon } from "lucide-react";
import { ChefHat, ChevronRight, History, LayoutGrid, ShoppingBag, TrendingUp, Truck, Users } from "lucide-react";
import { Icon } from "@fasolya/ui/components/Icon";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { changeAbout, sentence } from "@fasolya/ui/log-words";
import { pickText } from "@fasolya/services/text";
import { elapsed, formatMoney, formatNumber, formatDateTime, isolate, type Language } from "@fasolya/ui/i18n";
import type { DashboardState, Part } from "./dashboard.logic.ts";
import styles from "./dashboard.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; rtl: boolean; s: DashboardState; touch: boolean };
const money = (n: number, c: { code: string } | null | undefined, language: Language) => (c ? formatMoney(n, c.code, language) : "—");
const minutes = (from: number, now: number) => Math.max(0, Math.floor((now - from) / 60_000));

/** One card: its icon and small title, a › at its end that says it opens its page (owner, 2026-12-07: nothing showed
 *  the cards could be tapped), then what it holds; loading and a refusal look the same on every card. */
function Card<D>({ t, part, icon, title, href, s, wide, index, children }: Pick<P, "t" | "s"> & { part: Part<D>; icon: LucideIcon; title: string;
  href: string; wide?: boolean; index: number; children: (d: D) => ReactNode }) {
  const head = <><Icon icon={icon} size={14} /><span className={styles.titleText}>{title}</span><span className={styles.go}><Icon icon={ChevronRight} size={14} /></span></>;
  const body = part.error ? <span className={styles.refused}>{t(part.error)}</span>
    : part.data === undefined ? <Skeleton height={84} radius={8} /> : children(part.data);
  if (wide) {
    return (
      <m.section className={`${styles.card} ${styles.wide}`}
        initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: Math.min(index, 8) * 0.035, duration: 0.22 }}>
        <button type="button" className={`${styles.title} ${styles.wideHead}`} data-help="card" onClick={() => s.go(href)}>{head}</button>
        {body}
      </m.section>
    );
  }
  return (
    <m.button type="button" className={styles.card} data-help="card" onClick={() => s.go(href)}
      initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ delay: Math.min(index, 8) * 0.035, duration: 0.22 }}>
      <span className={styles.title}>{head}</span>
      {body}
    </m.button>
  );
}

/** The card's big number, and its lines: a label and its value at the reading end. */
function Big({ value, lines }: { value: ReactNode; lines: [string, ReactNode][] }) {
  return (
    <>
      <strong className={`numeric ${styles.big}`}>{value}</strong>
      {lines.map(([k, v]) => <span key={k} className={styles.line}><span>{k}</span><span className="numeric">{v}</span></span>)}
    </>
  );
}

export function Cards({ t, language, s }: Omit<P, "touch">) {
  const n = (x: number) => formatNumber(x, language);
  const c = { t, s };
  const zone = businessZone();   // the business's own time zone (zone.ts)
  const about = (action: string, d: Record<string, unknown>) => {
    const x = changeAbout(t, action, d, (name) => pickText(name as Parameters<typeof pickText>[0], language));
    return x ? `: ${isolate(x)}` : "";
  };
  // the six cards in one grid, and the latest changes under them taking the rest of the height (owner, 2026-12-06)
  return (
    <>
    <div className={styles.grid}>
      <Card {...c} index={0} part={s.sales} icon={TrendingUp} title={t("sales")} href="/reports/">
        {(d) => <Big value={money(d.sales.total, d.base, language)} lines={[[t("bills"), n(d.sales.bills)], [t("discounts"), money(d.sales.discounts, d.base, language)]]} />}
      </Card>
      {/* what must be paid, and what is late of it in red (owner, 2026-12-15: "we need to make payments and we forgot") */}
      <Card {...c} index={1} part={s.suppliers} icon={Truck} title={t("owe_suppliers")} href="/suppliers/">
        {({ base, x }) => <Big value={money(x.due, base, language)}
          lines={[[t("overdue"), x.overdueDue > 0 ? <b className={styles.late}>{money(x.overdueDue, base, language)}</b> : money(0, base, language)],
            [t("overdue_invoices"), n(x.overdue)]]} />}
      </Card>
      <Card {...c} index={2} part={s.customers} icon={Users} title={t("customers_owe")} href="/customers/">
        {({ base, x }) => <Big value={money(x.owed, base, language)} lines={[[t("unpaid_bills"), n(x.bills)], [t("customers"), n(x.customers)]]} />}
      </Card>
      <Card {...c} index={3} part={s.floor} icon={LayoutGrid} title={t("floor")} href="/floor/">
        {(d) => {
          const open = d.bills.filter((b) => b.idPlace !== null).length;
          return <Big value={t("of", { n: n(open), all: n(d.places.length) })}
            lines={[[t("tables_open"), n(open)], [t("wants_bill"), n(d.bills.filter((b) => b.idPlace !== null && b.billRequestedAt).length)]]} />;
          // both lines count tables only, as the big "1 of 4" does (owner, 2026-12-06): counting takeaways too read as
          // "8 tables want the bill" while 1 table was open
        }}
      </Card>
      <Card {...c} index={4} part={s.kitchen} icon={ChefHat} title={t("kitchen")} href="/kitchen/">
        {(d) => {
          const oldest = d.reduce((o, l) => Math.min(o, l.createdAt.getTime()), Infinity);
          return <Big value={t("dishes", { n: n(d.reduce((x, l) => x + l.quantity, 0)) })}
            lines={[[t("tickets"), n(new Set(d.map((l) => l.idBill)).size)], [t("oldest"), Number.isFinite(oldest) ? elapsed(minutes(oldest, s.now), t, language) : "—"]]} />;
        }}
      </Card>
      <Card {...c} index={5} part={s.orders} icon={ShoppingBag} title={t("online")} href="/online-orders/">
        {(d) => {
          const oldest = d.orders.reduce((o, x) => Math.min(o, x.createdAt.getTime()), Infinity);
          return <Big value={t("waiting", { n: n(d.orders.length) })}
            lines={[[t("oldest"), Number.isFinite(oldest) ? elapsed(minutes(oldest, s.now), t, language) : "—"], [t("expire_after"), t("min", { n: n(30) })]]} />;
        }}
      </Card>
    </div>
      <Card {...c} index={6} part={s.latest} icon={History} title={t("latest")} href="/logs/" wide>
        {/* nothing changed today: the same centred icon and line as every page's empty list (STRICT SCREEN RULES 23, 28);
            a grey line in the card's top corner left the rest of the card an empty box */}
        {(d) => d.length === 0 ? <span className={styles.empty}><Icon icon={History} /><span>{t("latest_none")}</span></span> : (
          <span className={styles.changes}>
            {d.map((e, i) => {
              const who = e.who.name ?? t(e.who.isOwner ? "owner" : "system");
              const prev = d[i - 1];
              const same = prev !== undefined && (prev.who.name ?? t(prev.who.isOwner ? "owner" : "system")) === who;
              return (
              <span key={e.id} className={styles.change}>
                {/* who, in a column of its own and only on the first of their changes in a row (owner, 2026-12-07, unslop pass:
                    "riva ·" on every line hid what changed); then the same words as Change history (shared log-words) and
                    what it was about, never the row's #id, a number the owner cannot use at a glance (owner, 2026-12-07) */}
                <span className={styles.who}>{same ? "" : isolate(who)}</span>
                <span className={styles.what}>{sentence(t, e.action, e.table, e.details)}{about(e.action, e.details)}</span>
                <span className="numeric">{formatDateTime(e.at, language, zone, { hour: "2-digit", minute: "2-digit", hourCycle: "h23" })}</span>
              </span>
              );
            })}
          </span>
        )}
      </Card>
    </>
  );
}
