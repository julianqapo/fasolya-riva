// apps/staff/app/(shared)/expenses/expenses.sections.tsx — the Expenses page's parts, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27); each view arranges them: Kinds and + Expense at the end of the top bar
// (the phone: Expenses or Drawer before them); the expenses as the shared Table (large screen: Date, Kind, Paid to, How,
// Amount; newest first, 50 at a time, sorted by the heading tapped) or a list (tablet, phone); "50 of 80 expenses · This
// month: X" under it; the cash drawer in the detail column (cash per currency and its tips, the cash put in or taken out,
// Cash in or out). A cancelled expense stays, faded. Every change opens a window (expenses.windows.tsx). Props in,
// callbacks out; no data access.
import { businessZone } from "@fasolya/services/zone";
import { AnimatePresence } from "motion/react";
import { Plus, Receipt, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatDateTime, formatMoney, formatNumber, isolate, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import type { ExpenseRow } from "@fasolya/services/expenses";
import type { ExpensesState } from "./expenses.logic.ts";
import styles from "./expenses.module.css";
import { retryHelps } from "@fasolya/services/errors";

export type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: ExpensesState; touch: boolean };
export const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, language) : formatNumber(n, language));
// dates in the business's own time zone (zone.ts), wherever the device is
const zone = () => businessZone();
const day = (d: Date, language: Language) => formatDateTime(d, language, zone(), { day: "numeric", month: "short" });
const when = (d: Date, language: Language) => formatDateTime(d, language, zone(), { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });

function Failed({ t, text, retry, touch }: { t: T; text: string; retry: () => void; touch: boolean }) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(text)}</p>
    {retryHelps(text) && <Button touch={touch} data-help="obvious" onClick={retry}>{t("retry")}</Button>}</div>;
}

/** Kinds and + Expense: small, at the end of the top bar (the phone: Kinds under the large title, + Expense in the action bar). */
export function TopTools({ t, s, add = true, touch = false }: Pick<P, "t" | "s"> & { add?: boolean; touch?: boolean }) {
  return (
    <>
      <Button touch={touch} className={touch ? undefined : styles.small} data-help="kinds" disabled={!s.data} onClick={(e) => s.open({ kind: "types" }, e.currentTarget.getBoundingClientRect())}>
        {t("kinds")}</Button>
      {add && <AddExpense t={t} s={s} touch={touch} />}
    </>
  );
}

/** + Expense: small in the top bar, or under the thumb in the phone's action bar. */
export function AddExpense({ t, s, touch = false }: Pick<P, "t" | "s"> & { touch?: boolean }) {
  return <Button variant="primary" touch={touch} className={touch ? undefined : styles.small} data-help="expense-add" disabled={!s.data}
    onClick={(e) => s.open({ kind: "expense" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} size={touch ? 18 : 14} />{t("add_short")}</Button>;
}

/** The phone: the expenses or the drawer, as Apple's segmented switch. */
export function PartStrip({ t, s }: Pick<P, "t" | "s">) {
  return <TileStrip label={t("show")} data-help="part" tiles={[{ id: 0, label: t("expenses") }, { id: 1, label: t("drawer_short") }]} selected={s.part}
    onPick={(id) => s.setPart(id as 0 | 1)} />;
}

const columns = (t: T): Column[] => [{ id: "date", label: t("col.date"), sortable: true }, { id: "kind", label: t("col.kind"), sortable: true },
  { id: "recipient", label: t("col.recipient"), sortable: true }, { id: "method", label: t("col.method"), sortable: true },
  { id: "amount", label: t("col.amount"), end: true, sortable: true }];
const empty = (t: T) => <div className={styles.empty}><Icon icon={Receipt} /><p>{t("empty.expenses")}</p></div>;
// a tap on an expense not cancelled opens it, to cancel it
const openRow = (s: ExpensesState, e: ExpenseRow, from: Element) => { if (!e.cancelled) s.open({ kind: "cancel_expense", expense: e }, from.getBoundingClientRect()); };

/** The large screen: the expenses in the shared Table, as designed. */
export function ExpenseTable({ t, language, s }: Omit<P, "touch">) {
  if (s.pageError) return <Failed t={t} text={s.pageError} retry={s.retryPage} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.tableLoading && s.shown.length === 0 && empty(t)}>
      {s.tableLoading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={5}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.shown.map((e) => (
        <tr key={e.id} className={e.cancelled ? styles.faded : ""} data-help="expense" tabIndex={e.cancelled ? -1 : 0} onClick={(ev) => openRow(s, e, ev.currentTarget)}
          onKeyDown={(ev) => { if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); openRow(s, e, ev.currentTarget); } }}>
          <td className="numeric">{day(e.createdAt, language)}</td>
          <td><b className={styles.cellName}>{isolate(e.kind)}</b>{e.cancelled && <> <span className={styles.badgeOff}>{t("cancelled")}</span></>}</td>
          <td>{e.recipient ? isolate(e.recipient) : "—"}{e.note && <div className={styles.subCell}>{isolate(e.note)}</div>}</td>
          <td>{t(`method.${e.method}`)}</td>
          <td className={`numeric ${styles.r}`}>{money(e.amount, e.currency, language)}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same expenses as one rounded list, its sort and "50 of 80" above it. */
export function ExpenseList({ t, language, s }: Omit<P, "touch">) {
  if (s.pageError) return <Failed t={t} text={s.pageError} retry={s.retryPage} touch />;
  if (!s.tableLoading && s.shown.length === 0) return empty(t);   // nothing to show: the message alone, centred in the page's part (STRICT SCREEN RULES 23)
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.tableLoading && [0, 1, 2].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.shown.map((e, i) => (
            <ListRow key={e.id} index={i}>
              <button type="button" className={`${styles.insetRow} ${e.cancelled ? styles.faded : ""}`} data-help="expense" disabled={e.cancelled}
                onClick={(ev) => openRow(s, e, ev.currentTarget)}>
                <span className={styles.rowText}>
                  <span><b className={styles.cellName}>{isolate(e.kind)}</b>{e.cancelled && <> <span className={styles.badgeOff}>{t("cancelled")}</span></>}</span>
                  <span className={styles.subCell}>{[day(e.createdAt, language), e.recipient ? isolate(e.recipient) : "", t(`method.${e.method}`)].filter(Boolean).join(" · ")}</span>
                </span>
                <span className={`numeric ${styles.amount}`}>{money(e.amount, e.currency, language)}</span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

/** Under the table: how many are loaded of how many, and what this month's expenses not cancelled come to. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return (
    <div className={styles.legend}>{!s.pageError && <span>{t("legend", { n: loadedOf(t, language, s.paging) })}</span>}   {/* a list that could not load has no count: "0 of 0" read as "none" */}
      {s.month !== null && <span className={`numeric ${styles.legendEnd}`}>{t("this_month", { amount: money(s.month, s.base, language) })}</span>}</div>
  );
}

/** The cash drawer in the detail column (on the phone, the Drawer part): the cash per currency and its tips, counted by the
 *  database from every payment, expense and cash move; the cash put in or taken out (a tap opens it, to cancel it); Cash
 *  in or out. */
export function DrawerDetail({ t, language, s, touch }: P) {
  const d = s.data;
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        <span className={styles.headSub}>{t("drawer_sub")}</span>
        <b className={styles.headTitle}>{t("drawer")}</b>
      </div>
      <div className={styles.lines}>
        {s.loadError && <Failed t={t} text={s.loadError} retry={s.retry} touch={touch} />}
        {s.loading && [0, 1].map((i) => <div key={i} className={styles.line}><Skeleton height={20} radius={6} /></div>)}
        {d?.drawer.map((x) => (
          <div key={x.currency.id} className={styles.line}>
            <span className={styles.rowText}><span>{x.currency.code}</span>
              <span className={styles.subCell}>{x.tips > 0 ? t("of_which_tips", { n: money(x.tips, x.currency, language) }) : t("no_tips")}</span></span>
            <b className={`numeric ${styles.amount}`}>{money(x.balance, x.currency, language)}</b>
          </div>
        ))}
        {d && <div className={styles.sec}>{t("moves")}</div>}
        {d?.moves.length === 0 && <div className={styles.line}><span className={styles.subCell}>{t("empty.moves")}</span></div>}
        <AnimatePresence mode="popLayout" initial={false}>
          {d?.moves.map((m, i) => (
            <ListRow key={m.id} index={i}>
              <button type="button" className={`${styles.moveRow} ${m.cancelled ? styles.faded : ""}`} data-help="cash-move" disabled={m.cancelled}
                onClick={(e) => s.open({ kind: "cancel_cash", move: m }, e.currentTarget.getBoundingClientRect())}>
                <span className={styles.rowText}>
                  <span>{t(m.isTipPayout ? "way.tips" : m.amount > 0 ? "way.in" : "way.out")}{m.cancelled && <> <span className={styles.badgeOff}>{t("cancelled")}</span></>}</span>
                  <span className={styles.subCell}>{[when(m.createdAt, language), m.isTipPayout ? t(`method.${m.method}`) : "", m.note ? isolate(m.note) : ""].filter(Boolean).join(" · ")}</span>
                </span>
                <span className={`numeric ${styles.amount} ${m.amount < 0 ? styles.out : ""}`}><bdi dir="ltr">{`${m.amount > 0 ? "+" : "−"}${money(Math.abs(m.amount), m.currency, language)}`}</bdi></span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <div className={styles.acts}>
        <Button variant="primary" touch={touch} data-help="cash-add" disabled={!d}
          onClick={(e) => s.open({ kind: "cash" }, e.currentTarget.getBoundingClientRect())}>{t("cash_in_out")}</Button>
      </div>
    </aside>
  );
}
