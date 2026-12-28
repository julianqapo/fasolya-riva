// apps/staff/app/(restaurant)/bill/bill.seat-name.ts — closing a bill on an app guest's confirmed debt when their account
// name (or the full name typed so far) is already another customer's (CUSTOMER NAME RULE, fn_close_debt). Keeps "Their full
// name" open across typing (after problem clears on the first keystroke) and picks the exact clashing guest from the
// database's refusal detail (table "debt_request", id) or effective-name fallback.
import { DbError } from "@fasolya/services/errors";
import type { DebtRequest } from "@fasolya/services/bills";
import type { Customer } from "@fasolya/services/customers";

const norm = (s: string | null | undefined) => (s ?? "").trim().toLowerCase();

/** Which confirmed guest clashed with an existing customer's name when close_bill refused with CUSTOMER_NAME_TAKEN.
 *  Prefers the exact debt_request id named by fn_close_debt's detail; falls back to matching each guest's effective name
 *  (typed full name, else account name) against the loaded customer list, then to the selected/unfilled confirmed guest so
 *  a stale or unloaded customer list never hides the full-name input. */
export function findClashingGuest(
  requests: readonly DebtRequest[],
  seatNames: Readonly<Record<number, string>>,
  customers: readonly Customer[] | null,
  currentSeat: number | null,
  error?: unknown,
): number | null {
  const confirmed = requests.filter((r) => r.status === "confirmed");
  if (confirmed.length === 0) return null;

  if (error instanceof DbError && error.table === "debt_request" && error.recordId !== undefined) {
    const exact = confirmed.find((r) => r.id === error.recordId);
    if (exact) return exact.idJoin;
  }

  const taken = new Set((customers ?? []).map((c) => norm(c.name)).filter(Boolean));
  if (taken.size > 0) {
    const matched = confirmed.find((r) => {
      const effective = norm(seatNames[r.idJoin]?.trim() || r.name);
      return effective.length > 0 && taken.has(effective);
    });
    if (matched) return matched.idJoin;
  }

  if (currentSeat !== null && confirmed.some((r) => r.idJoin === currentSeat)) return currentSeat;
  return confirmed.find((r) => !seatNames[r.idJoin]?.trim())?.idJoin ?? confirmed[0].idJoin;
}

/** Whether the Close window should show "Their full name" for the chosen guest: stays open once CUSTOMER_NAME_TAKEN flagged
 *  this guest (even after typing clears the error alert, or if backspaced empty) until the bill closes, the window reopens,
 *  or the debt request is taken back. */
export function shouldShowSeatName(
  seat: number | null,
  needed: Readonly<Record<number, boolean>>,
  seatNames: Readonly<Record<number, string>>,
  request: DebtRequest | null,
): boolean {
  return seat !== null && request?.status === "confirmed" && Boolean(needed[seat] || seatNames[seat]?.trim());
}
