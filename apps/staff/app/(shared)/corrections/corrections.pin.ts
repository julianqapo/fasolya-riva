// apps/staff/app/(shared)/corrections/corrections.pin.ts — Corrections: which closed bill the page reads and saves on. A
// window opened for a bill (Money back, Items back, fix a payment) keeps that bill's id; while it is open, that bill is the
// one read and saved on, whatever the list behind it shows by then (ONE RECORD, ITS OWN ANSWER, CLAUDE.md section 9).

import { coverIn, toBase, type BillDetail, type BillMoney } from "@fasolya/services/bills";
import { checkAmount, parseAmount, roundMoney } from "@fasolya/ui/i18n";

/** The bill to read and save on: the open window's own bill, else the one the page shows (the one tapped, or the first). */
export const billShown = (win: object | null, onPage: number | null): number | null =>
  win && "bill" in win && typeof win.bill === "number" ? win.bill : onPage;

/** True when the typed tab-reduction parts add up to more than the refund amount (rounded to 3 decimals so JS floats like
 *  0.1 + 0.2 = 0.30000000000000004 never falsely reject a valid decimal refund). */
export const tabMoreThanBack = (parts: readonly { amount?: number }[] | null, amount: number): boolean =>
  roundMoney((parts ?? []).reduce((sum, p) => sum + (p.amount ?? 0), 0)) > amount;

/** Active (not cancelled, not reversal) change rows linked to a payment row (id_payment_transaction). */
export const activeChangesOf = <T extends Pick<BillMoney, "isChange" | "isReversal" | "cancelled" | "idPayment">>(
  m: Pick<BillMoney, "id">, money: readonly T[]): T[] =>
  money.filter((c) => c.isChange && !c.isReversal && !c.cancelled && c.idPayment === m.id);

/** The single active change row linked to a payment, or null when the payment gave no cross-currency change. */
export const activeChangeOf = <T extends Pick<BillMoney, "isChange" | "isReversal" | "cancelled" | "idPayment">>(
  m: Pick<BillMoney, "id">, money: readonly T[]): T | null =>
  activeChangesOf(m, money)[0] ?? null;

/** Parses an optional change-back input: blank or zero → 0, positive valid amount → number, negative/invalid → null. */
export const parseChangeAmount = (text: string): number | null => (!text.trim() ? 0 : parseAmount(text));

/** Checks an optional change-back input and preserves specific error codes (AMOUNT_DECIMALS, NUMBER_TOO_BIG, NEGATIVE_VALUE). */
export const checkChangeAmount = (text: string): { ok: true; value: number } | { ok: false; code: string } => {
  if (!text.trim()) return { ok: true, value: 0 };
  const r = checkAmount(text);
  return r.ok ? r : { ok: false, code: r.code === "EMPTY" || r.code === "INVALID" ? "INVALID_VALUE" : r.code };
};

/** WRONG RATE CORRECTION RULE: a payment can be revalued at today's rate when it is in a foreign currency, OR when any
 *  active change row linked to it (id_payment_transaction) is in a foreign currency (matching correct_transaction.sql). */
export const canRevalue = (m: Pick<BillMoney, "id" | "currency">, money: Pick<BillMoney, "isChange" | "isReversal" | "cancelled" | "idPayment" | "currency">[]): boolean =>
  !m.currency.isBase || activeChangesOf(m, money).some((c) => !c.currency.isBase);

type RateSource = Pick<BillDetail, "base" | "rates">;
type MoneyForFix = Pick<BillMoney, "id" | "amount" | "base" | "currency" | "rate">;

const rateOf = (idCurrency: number, sameAs: MoneyForFix | null, d: RateSource): string | null => {
  if (sameAs && sameAs.currency.id === idCurrency) {
    if (sameAs.rate) return sameAs.rate;
    return sameAs.currency.isBase ? "1" : d.rates[idCurrency] ?? null;
  }
  return idCurrency === d.base.id ? "1" : d.rates[idCurrency] ?? null;
};

/** Computes the old and new net base amounts (payment minus change) and their difference for Fix a payment, matching
 *  correct_transaction.sql's CORRECTION RATE RULE (same-currency edits keep the original row's rate; another currency uses
 *  today's rate). Returns null if a needed exchange rate or conversion is missing. */
export function fixNetDelta(
  m: MoneyForFix,
  oldChanges: readonly MoneyForFix[],
  next: { idCurrency: number; amount: number; changeAmount: number; changeIdCurrency: number | null },
  d: RateSource,
): { oldNetBase: number; newNetBase: number; delta: number } | null {
  const oldNetBase = roundMoney(m.base + oldChanges.reduce((sum, c) => sum + c.base, 0));
  let newPayBase: number | null;
  if (next.idCurrency === m.currency.id && next.amount === m.amount) newPayBase = m.base;
  else {
    const r = rateOf(next.idCurrency, m, d);
    newPayBase = r === null ? null : toBase(next.amount, r);
  }
  if (newPayBase === null) return null;
  let newChangeBase = 0;
  if (next.changeAmount > 0) {
    if (next.changeIdCurrency === null) return null;
    const oldSingle = oldChanges.length === 1 ? oldChanges[0] : null;
    if (oldSingle && next.changeIdCurrency === oldSingle.currency.id && next.changeAmount === Math.abs(oldSingle.amount)) {
      newChangeBase = Math.abs(oldSingle.base);
    } else {
      const r = rateOf(next.changeIdCurrency, oldSingle, d);
      const b = r === null ? null : toBase(next.changeAmount, r);
      if (b === null) return null;
      newChangeBase = b;
    }
  }
  const newNetBase = roundMoney(newPayBase - newChangeBase);
  return { oldNetBase, newNetBase, delta: roundMoney(newNetBase - oldNetBase) };
}

/** Exact change in `changeIdCurrency` that keeps the bill balanced at the original payment's net base amount (`oldNetBase`),
 *  or null when the new payment does not exceed `oldNetBase`, currencies match, or a rate is missing. */
export function exactChangeFor(
  m: MoneyForFix,
  oldChanges: readonly MoneyForFix[],
  payAmount: number,
  payIdCurrency: number,
  changeIdCurrency: number,
  d: RateSource,
): number | null {
  if (payIdCurrency === changeIdCurrency || payAmount <= 0) return null;
  const oldNetBase = roundMoney(m.base + oldChanges.reduce((sum, c) => sum + c.base, 0));
  const payBase = payIdCurrency === m.currency.id && payAmount === m.amount
    ? m.base
    : ((r) => (r === null ? null : toBase(payAmount, r)))(rateOf(payIdCurrency, m, d));
  if (payBase === null) return null;
  const extra = roundMoney(payBase - oldNetBase);
  if (extra <= 0) return null;
  const oldSingle = oldChanges.length === 1 ? oldChanges[0] : null;
  const chgRate = rateOf(changeIdCurrency, oldSingle, d);
  if (chgRate === null) return null;
  return changeIdCurrency === d.base.id ? extra : coverIn(extra, chgRate);
}
