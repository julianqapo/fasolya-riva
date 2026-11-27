// apps/staff/app/(shared)/expenses/expenses.sections.tsx — the Expenses page's parts, the same in every layout; each view
// arranges them: the kinds of expense as tiles on the header band, the expenses, and the drawer (cash per currency, the
// staff's tips, cash put in or taken out). Every change opens a window (expenses.windows.tsx). Props in, callbacks out.
import { AnimatePresence } from "motion/react";
import { ArrowDownToLine, ArrowUpFromLine, Ban, HandCoins, Plus, Receipt, Settings2, TriangleAlert, Wallet } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatDateTime, formatMoney, formatNumber, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import type { ExpensesState } from "./expenses.logic.ts";
import styles from "./expenses.module.css";

export type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: ExpensesState; touch: boolean };
export const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, c.decimals, language) : "");
// shortcut: dates in the device's time zone (the session does not carry the business's yet); upgrade when it does
const when = (d: Date, language: Language) => formatDateTime(d, language, Intl.DateTimeFormat().resolvedOptions().timeZone, { dateStyle: "medium", timeStyle: "short" });

/** All and each kind of expense on the header band, each with its count. */
export function KindStrip({ t, language, s }: Omit<P, "touch">) {
  const tiles = [{ id: "all" as number | string, label: t("all"), count: formatNumber(s.counts.all ?? 0, language) },
    ...(s.data?.types ?? []).map((x) => ({ id: x.id as number | string, label: x.name, count: formatNumber(s.counts[x.id] ?? 0, language) }))];
  return <TileStrip label={t("kinds")} data-help="expense-kind" tiles={tiles} selected={s.kind} onPick={(id) => s.setKind(id as number | "all")} />;
}

function Failed({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError ?? "error.UNKNOWN")}</p>
    <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>;
}

/** The expenses, newest first; a cancelled one stays, struck through. */
export function ExpenseList({ t, language, s, touch }: P) {
  if (s.loadError) return <Failed t={t} s={s} touch={touch} />;
  if (s.loading) return <div className={styles.list}>{[0, 1, 2].map((i) => <Skeleton key={i} height={64} radius={18} />)}</div>;
  if (s.shown.length === 0) return <div className={styles.empty}><Icon icon={Receipt} /><p>{t("empty.expenses")}</p></div>;
  return (
    <div className={styles.list}>
      <AnimatePresence mode="popLayout" initial={false}>
        {s.shown.map((e, i) => (
          <ListRow key={e.id} index={i}>
            <button type="button" className={`${styles.row} ${e.cancelled ? styles.cancelled : ""}`} data-help="expense" disabled={e.cancelled}
              onClick={(ev) => s.open({ kind: "cancel_expense", expense: e }, ev.currentTarget.getBoundingClientRect())}>
              <span className={styles.icon}><Icon icon={e.cancelled ? Ban : Receipt} size={18} /></span>
              <span className={styles.rowText}>
                <span className={styles.name}>{s.typeName(e.idType)} · {e.recipient}</span>
                <span className={styles.meta}>{e.cancelled ? t("cancelled") : [t(`method.${e.method}`), when(e.createdAt, language), e.note ?? ""].filter(Boolean).join(" · ")}</span>
              </span>
              <span className={`numeric ${styles.amount}`}>{money(e.amount, e.currency, language)}</span>
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

export function ExpenseActions({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <div className={styles.actions}>
      <Button touch={touch} data-help="kinds" disabled={!s.data} onClick={(e) => s.open({ kind: "types" }, e.currentTarget.getBoundingClientRect())}>
        <Icon icon={Settings2} />{t("kinds")}</Button>
      <Button variant="primary" touch={touch} className={styles.grow} data-help="expense-add" disabled={!s.data}
        onClick={(e) => s.open({ kind: "expense" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} />{t("add_expense")}</Button>
    </div>
  );
}

/** The drawer: the cash per currency (and the staff's tips in it), then the cash put in or taken out. */
export function DrawerPart({ t, language, s, touch }: P) {
  if (s.loadError) return null;
  if (s.loading) return <div className={styles.list}>{[0, 1].map((i) => <Skeleton key={i} height={80} radius={18} />)}</div>;
  const d = s.data!;
  return (
    <div className={styles.list}>
      <div className={styles.cash}>
        {d.drawer.map((x) => (
          <div key={x.currency.id} className={styles.cashCard}>
            <span className={styles.meta}><Icon icon={Wallet} size={14} />{t("in_drawer")}</span>
            <strong className={`numeric ${styles.cashValue}`}>{money(x.balance, x.currency, language)}</strong>
            {x.tips > 0 && <span className={styles.tips}><Icon icon={HandCoins} size={14} />{t("of_which_tips", { n: money(x.tips, x.currency, language) })}</span>}
          </div>
        ))}
      </div>
      <h3 className={styles.sub}>{t("moves")}</h3>
      {d.moves.length === 0 && <p className={styles.hint}>{t("empty.moves")}</p>}
      <AnimatePresence mode="popLayout" initial={false}>
        {d.moves.map((m, i) => (
          <ListRow key={m.id} index={i}>
            <button type="button" className={`${styles.row} ${m.cancelled ? styles.cancelled : ""}`} data-help="cash-move" disabled={m.cancelled}
              onClick={(e) => s.open({ kind: "cancel_cash", move: m }, e.currentTarget.getBoundingClientRect())}>
              <span className={`${styles.icon} ${m.amount > 0 ? styles.in : ""}`}><Icon icon={m.cancelled ? Ban : m.amount > 0 ? ArrowDownToLine : m.isTipPayout ? HandCoins : ArrowUpFromLine} size={18} /></span>
              <span className={styles.rowText}>
                <span className={styles.name}>{t(m.isTipPayout ? "way.tips" : m.amount > 0 ? "way.in" : "way.out")}</span>
                <span className={styles.meta}>{m.cancelled ? t("cancelled") : [when(m.createdAt, language), m.note ?? ""].filter(Boolean).join(" · ")}</span>
              </span>
              <span className={`numeric ${styles.amount}`}>{m.amount > 0 ? "+" : "−"}{money(Math.abs(m.amount), m.currency, language)}</span>
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

export function DrawerActions({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <Button variant="primary" touch={touch} className={styles.grow} data-help="cash-add" disabled={!s.data}
    onClick={(e) => s.open({ kind: "cash" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Wallet} />{t("cash_in_out")}</Button>;
}

/** The phone's bottom bar: the kinds, cash in or out, and Add expense. */
export function PhoneActions({ t, s }: Pick<P, "t" | "s">) {
  return (
    <div className={styles.phoneBar}>
      <Button touch data-help="kinds" disabled={!s.data} aria-label={t("kinds")} title={t("kinds")}
        onClick={(e) => s.open({ kind: "types" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Settings2} /></Button>
      <Button touch data-help="cash-add" disabled={!s.data} onClick={(e) => s.open({ kind: "cash" }, e.currentTarget.getBoundingClientRect())}>
        <Icon icon={Wallet} />{t("cash")}</Button>
      <Button variant="primary" touch data-help="expense-add" disabled={!s.data}
        onClick={(e) => s.open({ kind: "expense" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} />{t("add_short")}</Button>
    </div>
  );
}
