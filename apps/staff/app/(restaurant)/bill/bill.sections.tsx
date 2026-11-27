// apps/staff/app/(restaurant)/bill/bill.sections.tsx — the Bill page's parts, the same in every layout; each view arranges
// them: the totals on the header band (with Back to the floor), the items sent, the money taken, and the actions under
// each. Every change opens a window (bill.windows.tsx). Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { ArrowLeft, ArrowRight, BadgePercent, Ban, ChefHat, CircleCheck, Coins, Lock, Plus, Receipt, TriangleAlert, Wallet } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { AnimatedNumber } from "@fasolya/ui/components/AnimatedNumber";
import { formatMoney, formatNumber, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import type { BillMoney, Currency } from "@fasolya/services/bills";
import type { BillState } from "./bill.logic.ts";
import styles from "./bill.module.css";

export type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; rtl: boolean; s: BillState; touch: boolean };

export const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, c.decimals, language) : "");
const MONEY_TYPES = ["payment", "debt", "write_off", "refund", "tip", "debt_payment"];
export const moneyType = (t: T, m: BillMoney) => t(MONEY_TYPES.includes(m.type) ? `money.${m.type}` : "money.other");

/** The bill's name: its table, or takeaway with its number. */
export function billTitle(t: T, language: Language, s: BillState) {
  const b = s.bill;
  if (!b) return t("title");
  if (b.place) return t("table", { n: `${formatNumber(b.place.number, language)}${b.place.label ? ` ${b.place.label}` : ""}` });
  return t("takeaway_bill", { n: formatNumber(b.id, language) });
}

/** On the header band: Back to the floor, and the bill's total, what was paid and what is left. */
export function BillBand({ t, language, rtl, s, back = true }: Omit<P, "touch"> & { back?: boolean }) {
  const b = s.bill;
  const c = s.base;
  // the number big, its currency small beside it (under it when the tile is narrow): never cut
  const stat = (label: string, value: number, tone?: string) => (
    <div className={`${styles.stat} ${tone ?? ""}`}>
      <span className={styles.statLabel}>{label}</span>
      <span className={styles.statLine}>
        <strong className={`numeric ${styles.statValue}`}>
          {b && c ? <AnimatedNumber value={value} format={(n) => formatNumber(Math.round(n) / 10 ** c.decimals, language, c.decimals)} /> : "…"}</strong>
        <span className={styles.statCode}>{c?.code}</span>
      </span>
    </div>
  );
  return (
    <div className={styles.band}>
      {back && <button type="button" className={styles.backButton} data-help="back" onClick={s.back}>
        <Icon icon={rtl ? ArrowRight : ArrowLeft} size={18} />{t("back")}</button>}
      <div className={styles.stats}>
        {stat(t("total"), b?.finalTotal ?? 0)}
        {stat(t("paid"), Math.min(b?.paid ?? 0, b?.finalTotal ?? 0))}
        {stat(t("left"), s.left, s.left > 0 ? styles.statLeft : styles.statDone)}
      </div>
    </div>
  );
}

function Problem({ t, s }: Pick<P, "t" | "s">) {
  return (
    <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError ?? "error.UNKNOWN")}</p>
      <Button data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>
  );
}

/** The items sent to the kitchen, each with how many, its note, cooking or ready, and its amount; tap one to cancel it. */
export function ItemsList({ t, language, s }: Omit<P, "touch" | "rtl">) {
  if (s.loadError) return <Problem t={t} s={s} />;
  const b = s.bill;
  if (!b) return <div className={styles.list}>{[0, 1, 2, 3].map((i) => <Skeleton key={i} height={64} radius={18} />)}</div>;
  return (
    <div className={styles.list}>
      {b.isClosed && <p className={styles.closedNote}><Icon icon={Lock} size={16} />{t("closed_note")}</p>}
      {b.lines.length === 0 && <div className={styles.empty}><Icon icon={ChefHat} /><p>{t("empty.items")}</p></div>}
      <AnimatePresence mode="popLayout" initial={false}>
        {b.lines.map((l, i) => (
          <ListRow key={l.id} index={i}>
            <button type="button" className={styles.row} data-help="line" disabled={b.isClosed}
              onClick={(e) => s.open({ kind: "line", line: l }, e.currentTarget.getBoundingClientRect())}>
              <span className={`numeric ${styles.qty}`}>{formatNumber(l.quantity, language, Number.isInteger(l.quantity) ? 0 : 2)}×</span>
              <span className={styles.rowText}>
                <span className={styles.rowTitle}>{pickText(l.name, language)}</span>
                <span className={styles.rowMeta}>
                  <span className={`${styles.chip} ${l.isDone ? styles.chipDone : ""}`}>
                    <Icon icon={l.isDone ? CircleCheck : ChefHat} size={14} />{t(l.isDone ? "line.ready" : "line.cooking")}</span>
                  {l.note && <span className={styles.rowNote}>{l.note}</span>}
                </span>
              </span>
              <span className={`numeric ${styles.amount}`}>{money(l.price * l.quantity, b.base, language)}</span>
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
      {b.discount && (
        <div className={styles.discountRow}>
          <Icon icon={BadgePercent} size={18} />
          <span className={styles.rowTitle}>{b.discount.type === "percent"
            ? t("discount.percent_line", { n: formatNumber(b.discount.value, language, Number.isInteger(b.discount.value) ? 0 : 2) })
            : t("discount.amount_line")}</span>
          <span className={`numeric ${styles.amount}`}>−{money(b.total - b.finalTotal, b.base, language)}</span>
        </div>
      )}
    </div>
  );
}

/** Add items and Discount, under the items. */
export function ItemsActions({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const closed = !s.bill || s.bill.isClosed;
  return (
    <div className={styles.actions}>
      <Button touch={touch} data-help="discount" disabled={closed || s.bill?.lines.length === 0}
        onClick={(e) => s.open({ kind: "discount" }, e.currentTarget.getBoundingClientRect())}><Icon icon={BadgePercent} />{t("discount")}</Button>
      <Button variant="primary" touch={touch} className={styles.grow} data-help="item-add" disabled={closed}
        onClick={(e) => s.open({ kind: "add" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} />{t("items.add")}</Button>
    </div>
  );
}

/** The money taken on the bill: payments, a debt, a write-off; a cancelled one stays, struck through. */
export function MoneyList({ t, language, s }: Omit<P, "touch" | "rtl">) {
  if (s.loadError) return null;
  const b = s.bill;
  if (!b) return <div className={styles.list}>{[0, 1].map((i) => <Skeleton key={i} height={56} radius={18} />)}</div>;
  const rows = b.money.filter((m) => !m.isReversal && !m.isChange);
  return (
    <div className={styles.list}>
      {rows.length === 0 && <div className={styles.empty}><Icon icon={Wallet} /><p>{t("empty.money")}</p></div>}
      <AnimatePresence mode="popLayout" initial={false}>
        {rows.map((m, i) => (
          <ListRow key={m.id} index={i}>
            <button type="button" className={`${styles.row} ${m.cancelled ? styles.cancelled : ""}`} data-help="money"
              disabled={b.isClosed || m.cancelled} onClick={(e) => s.open({ kind: "money", money: m }, e.currentTarget.getBoundingClientRect())}>
              <span className={styles.moneyIcon}><Icon icon={m.cancelled ? Ban : m.type === "payment" ? Coins : Receipt} size={18} /></span>
              <span className={styles.rowText}>
                <span className={styles.rowTitle}>{moneyType(t, m)}</span>
                <span className={styles.rowNote}>{m.cancelled ? t("money.cancelled") : m.method ? t(`method.${m.method}`) : ""}</span>
              </span>
              <span className={`numeric ${styles.amount}`}>{money(m.amount, m.currency, language)}</span>
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

/** Take payment and Close bill, under the money. */
export function MoneyActions({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const closed = !s.bill || s.bill.isClosed;
  return (
    <div className={styles.actions}>
      <Button touch={touch} data-help="pay" disabled={closed || s.left === 0}
        onClick={(e) => s.open({ kind: "pay" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Coins} />{t("pay")}</Button>
      <Button variant="primary" touch={touch} className={styles.grow} data-help="close-bill" disabled={closed}
        onClick={(e) => s.open({ kind: "close" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Lock} />{t("close_bill")}</Button>
    </div>
  );
}

/** The phone's bottom bar: Pay, Close and Add, in one row under the thumb. */
export function PhoneActions({ t, s }: Pick<P, "t" | "s">) {
  const closed = !s.bill || s.bill.isClosed;
  return (
    <div className={styles.phoneBar}>
      <Button touch data-help="pay" disabled={closed || s.left === 0} onClick={(e) => s.open({ kind: "pay" }, e.currentTarget.getBoundingClientRect())}>
        <Icon icon={Coins} />{t("pay_short")}</Button>
      <Button touch data-help="close-bill" disabled={closed} onClick={(e) => s.open({ kind: "close" }, e.currentTarget.getBoundingClientRect())}>
        <Icon icon={Lock} />{t("close_short")}</Button>
      <Button variant="primary" touch data-help="item-add" disabled={closed}
        onClick={(e) => s.open({ kind: "add" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} />{t("items.add_short")}</Button>
    </div>
  );
}

/** The phone's Discount, small in the items' title bar, so the items keep the room (Add items sits in the bottom bar). */
export function DiscountButton({ t, s }: Pick<P, "t" | "s">) {
  return (
    <Button className={styles.titleButton} data-help="discount" disabled={!s.bill || s.bill.isClosed || s.bill.lines.length === 0}
      onClick={(e) => s.open({ kind: "discount" }, e.currentTarget.getBoundingClientRect())}><Icon icon={BadgePercent} />{t("discount")}</Button>
  );
}
