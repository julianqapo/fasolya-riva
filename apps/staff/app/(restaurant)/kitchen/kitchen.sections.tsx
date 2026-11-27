// apps/staff/app/(restaurant)/kitchen/kitchen.sections.tsx — the Kitchen page's parts, the same in every layout: the
// filter tiles on the header band and the tickets, one per table or takeaway order, oldest first, each dish a big row
// to tap when it is ready. Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { Check, CheckCheck, ChefHat, Clock, ShoppingBag, TriangleAlert, Utensils } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatNumber, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import { LATE_MINUTES, type KitchenState, type Ticket } from "./kitchen.logic.ts";
import styles from "./kitchen.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: KitchenState; touch: boolean };

/** All, tables and takeaway on the header band, each with how many tickets wait. */
export function FilterStrip({ t, language, s }: Omit<P, "touch">) {
  const tiles = (["all", "tables", "takeaway"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="kitchen-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

function TicketCard({ t, language, s, x, touch }: P & { x: Ticket }) {
  const wait = s.minutes(x.since);
  const late = wait >= LATE_MINUTES;
  return (
    <article className={`${styles.ticket} ${late ? styles.late : ""}`}>
      <header className={styles.ticketHead}>
        <span className={styles.badge}>{x.takeaway ? <Icon icon={ShoppingBag} size={22} /> : <strong>{formatNumber(x.placeNumber ?? 0, language)}</strong>}</span>
        <span className={styles.headText}>
          <span className={styles.title}>{x.takeaway ? t("takeaway", { n: formatNumber(x.idBill, language) }) : t("table", { n: formatNumber(x.placeNumber ?? 0, language) })}</span>
          <span className={styles.wait}><Icon icon={Clock} size={14} />{t("minutes", { n: formatNumber(wait, language) })}{late ? ` · ${t("late")}` : ""}</span>
        </span>
      </header>
      <ul className={styles.lines}>
        <AnimatePresence mode="popLayout" initial={false}>
          {x.lines.map((l, i) => (
            <ListRow key={l.id} index={i}>
              <li>
                <button type="button" className={styles.line} data-help="dish-ready" disabled={s.doing.has(l.id)} aria-busy={s.doing.has(l.id)}
                  onClick={() => void s.done([l.id])}>
                  <span className={`numeric ${styles.qty}`}>{formatNumber(l.quantity, language, Number.isInteger(l.quantity) ? 0 : 2)}×</span>
                  <span className={styles.lineText}>
                    <span className={styles.name}>{pickText(l.name, language)}</span>
                    {l.note && <span className={styles.note}>{l.note}</span>}
                  </span>
                  <span className={styles.tick}><Icon icon={Check} size={18} /></span>
                </button>
              </li>
            </ListRow>
          ))}
        </AnimatePresence>
      </ul>
      <footer className={styles.ticketFoot}>
        <Button touch={touch} variant="primary" className={styles.grow} data-help="ticket-ready"
          disabled={x.lines.every((l) => s.doing.has(l.id))} onClick={() => void s.done(x.lines.map((l) => l.id))}>
          <Icon icon={CheckCheck} />{t("all_ready")}</Button>
      </footer>
    </article>
  );
}

/** Every ticket still cooking, oldest first, as many columns as the screen has room for. */
export function Tickets({ t, language, s, touch }: P) {
  if (s.loadError) return (
    <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
      <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>
  );
  if (s.loading) return <div className={styles.grid}>{[0, 1, 2].map((i) => <Skeleton key={i} height={240} radius={24} />)}</div>;
  if (s.tickets.length === 0) return (
    <div className={styles.empty}><Icon icon={s.filter === "all" ? ChefHat : Utensils} /><p>{t("empty")}</p></div>
  );
  return (
    <div className={styles.grid}>
      <AnimatePresence mode="popLayout" initial={false}>
        {s.tickets.map((x, i) => <ListRow key={x.idBill} index={i}><TicketCard t={t} language={language} s={s} x={x} touch={touch} /></ListRow>)}
      </AnimatePresence>
    </div>
  );
}
