// shared/services/request-key.ts — a new random request key (REQUEST KEY RULE: "Try again" sends the same key, so an
// action whose reply was lost is never saved twice). A version-4 UUID made with crypto.getRandomValues, never
// crypto.randomUUID: browsers give randomUUID only on padlock (https) pages, and the shop PC's emergency page is plain http
// (CLAUDE.md section 2, Local address and HTTPS, step 5).
import { NO_ANSWER } from "./errors.ts";

export function newRequestKey(): string {
  const b = crypto.getRandomValues(new Uint8Array(16));
  b[6] = (b[6] & 0x0f) | 0x40;   // version 4
  b[8] = (b[8] & 0x3f) | 0x80;   // the RFC 4122 variant
  const h = [...b].map((x) => x.toString(16).padStart(2, "0")).join("");
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`;
}

/**
 * A page's request keys, one per action on one thing (REQUEST KEY RULE): each kept in memory until its action is saved, also
 * when its window is closed, so a retry from the window opened again is never saved twice (2026-12-11). A key kept through a
 * closed window is marked (`left`): the next save with it is either that retry or a new action with the same values, and the
 * database answers both with the first try's result, saving nothing new. The page then says so (SAVED_WITH_EARLIER) and the
 * next tap gets a new key (owner, 2026-12-15). Why: the second of two equal actions was lost while the screen said "saved".
 * Example: expenditure.amount 5,000 to Ali is saved at 14:00, its reply lost; at 16:00 a second 5,000 to Ali was answered
 * "Expense saved" and no row was added, so the drawer held 5,000 less than business_summary.balance said.
 */
/**
 * FREEZE RULE (owner, 2026-12-16): after a save fails, its fields freeze. "Try again" sends the exact same
 * request with the same key; to change anything, staff cancel (close the window / clear the Bill) and start
 * fresh with a new key. Why: the key does not carry the typed values, so changing a value (example: the note
 * on a stock movement) and retrying with the same key made the database answer with the first try's result:
 * the screen said "saved" and the change was never saved. This class owns the rule in one place: a page marks
 * the failed action `freeze`, asks `frozen`, and `cancel` forgets the frozen keys so the next try is new.
 * Changing the decision later (freeze or not) is an edit here and in Modal's `frozen` prop, nowhere else.
 * Only when no answer came (owner, 2026-12-18; `failed`): a refusal from the database saved nothing, so its fields stay
 * open. Inventory uses `failed`; the other pages still `freeze` on every failure. A page moved to `failed` needs its keyed
 * functions to look their key up before any check (9 of the online payment and bill functions check first).
 */
export class RequestKeys<K = string> {
  private readonly kept = new Map<K, { key: string; left: boolean; frozen: boolean }>();
  /** The action's key: the one kept since its last try, else a new one. */
  key(what: K): string {
    let k = this.kept.get(what);
    if (!k) { k = { key: newRequestKey(), left: false, frozen: false }; this.kept.set(what, k); }
    return k.key;
  }
  has(what: K): boolean { return this.kept.has(what); }
  /** The save failed: its fields freeze until it is saved or cancelled (FREEZE RULE). */
  freeze(what: K): void { const k = this.kept.get(what); if (k) k.frozen = true; }
  /** The save failed with `code`. No answer came (NO_ANSWER): it may have been saved, so its fields freeze (FREEZE RULE).
   *  Any other code is the database's refusal: a function that looks its key up before any check (Inventory's: guarded by
   *  inventory.saves.test.ts) then saved nothing under this key; the key goes and nothing freezes, so the person fixes what was refused and the next tap is a
   *  new action (owner, 2026-12-18). Example: product_finish.item_left 2, 3 typed: "Not enough left" with the number still
   *  editable, where before it was locked and Save sent 3 again. */
  failed(what: K, code: string): void { if (NO_ANSWER.includes(code)) this.freeze(what); else this.kept.delete(what); }
  /** True while any kept action (or any `which` picks) is frozen: its window's fields stay as they were sent. A page with
   *  several things saving at once asks per thing (the Bill: its dishes, `send`, apart from its windows), so one failed
   *  save never locks another. Example: a failed Send locked Take payment on Cash and the whole amount left. */
  frozen(which: (what: K) => boolean = () => true): boolean { for (const [w, k] of this.kept) if (k.frozen && which(w)) return true; return false; }
  /** Cancel: forget the frozen actions `which` picks, so starting again gets a new key (FREEZE RULE). Keys never sent stay. */
  cancel(which: (what: K) => boolean = () => true): void { for (const [w, k] of this.kept) if (k.frozen && which(w)) this.kept.delete(w); }
  /** The action was saved, or refused as REQUEST_KEY_REUSED: its next tap is a new action with a new key. */
  delete(what: K): void { this.kept.delete(what); }
  /** Its window was closed (the Bill: its dishes cleared): the keys kept now (or only those `which` picks) belong to a try left behind. */
  leave(which: (what: K) => boolean = () => true): void {
    for (const [w, k] of this.kept) if (which(w)) k.left = true;
  }
  /** True when `what`'s key was kept through a closed window: a save with it may be a new action the database counts as the first. */
  left(what: K): boolean { return this.kept.get(what)?.left ?? false; }
}
