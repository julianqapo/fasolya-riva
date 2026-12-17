// shared/services/request-key.ts — a new random request key (REQUEST KEY RULE: "Try again" sends the same key, so an
// action whose reply was lost is never saved twice). A version-4 UUID made with crypto.getRandomValues, never
// crypto.randomUUID: browsers give randomUUID only on padlock (https) pages, and the shop PC's emergency page is plain http
// (CLAUDE.md section 2, Local address and HTTPS, step 5).
import { errorCode, wasRefused } from "./errors.ts";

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
 * FREEZE RULE (owner, 2026-12-16; narrowed 2026-12-17): after a save whose answer is not known (no connection, no answer in
 * time, the shop PC's database busy), that save's own fields freeze. "Try again" sends the exact same request with the same
 * key; to change anything, staff cancel (close the window / clear the Bill's dishes) and start fresh with a new key. Why: the
 * key does not carry the typed values, so changing a value (example: the note on a stock movement) and retrying with the same
 * key made the database answer with the first try's result: the screen said "saved" and the change was never saved.
 * A save the database refused ("not enough stock") saved nothing: its key is forgotten and its fields stay open. Why: staff
 * typed a 14-line invoice again because one quantity was wrong. This class owns the rule in one place: a page hands every
 * failure to `failed`, shows `frozen`, and `cancel` forgets the frozen keys so the next try is new.
 */
type Kept = { key: string; left: boolean; frozen: boolean; unsure: boolean; windowOpen: boolean };
/** The codes the database raises before it looks at the key (fn_staff_login): they do not say whether an earlier try of the same
 *  save was saved. Example: 20,000 is saved, its reply lost, the owner takes the permission away, and Try again says NO_PERMISSION. */
export const BEFORE_THE_KEY = ["NO_PERMISSION", "STAFF_INACTIVE", "LOGIN_AGAIN", "BUSINESS_CLOSED", "SERVER_REPLACED", "SYNC_LOCKDOWN"];

export class RequestKeys<K = string> {
  private readonly kept = new Map<K, Kept>();
  private readonly onFrozen: ((frozen: readonly K[]) => void) | undefined;
  private told: readonly K[] = [];
  /** `onFrozen` hears the frozen actions each time they change (a page's state setter). Why here and not in each page: a page
   *  told it on a failure only, so after a Try again that worked, the next window opened was still locked (2026-12-17). */
  constructor(onFrozen?: (frozen: readonly K[]) => void) { this.onFrozen = onFrozen; }
  private tell(): void {
    const now = [...this.kept].filter(([, k]) => k.frozen).map(([w]) => w);
    if (now.length === this.told.length && now.every((w, i) => w === this.told[i])) return;
    this.told = now; this.onFrozen?.(now);
  }
  /** The action's key, as it is sent: the one kept since its last try, else a new one. */
  key(what: K): string {
    let k = this.kept.get(what);
    if (!k) { k = { key: newRequestKey(), left: false, frozen: false, unsure: false, windowOpen: true }; this.kept.set(what, k); }
    k.windowOpen = true;
    return k.key;
  }
  has(what: K): boolean { return this.kept.has(what); }
  /** The save failed (FREEZE RULE). Refused by the database: nothing was saved, so its key is forgotten and its fields stay open.
   *  Anything else may have been saved: its fields freeze until it is saved or cancelled, unless its window is closed already
   *  (the key is then one left behind, `left`). */
  failed(what: K, e: unknown): void {
    const k = this.kept.get(what);
    if (!k) return;
    if (wasRefused(e) && !(k.unsure && BEFORE_THE_KEY.includes(errorCode(e)))) this.kept.delete(what);
    else { k.unsure = true; k.frozen = k.windowOpen; }
    this.tell();
  }
  /** Whether this action's fields stay as they were sent. */
  frozen(what: K): boolean { return this.kept.get(what)?.frozen ?? false; }
  /** Cancel: forget the frozen actions `which` picks, so starting again gets a new key (FREEZE RULE). Keys never sent stay. */
  cancel(which: (what: K) => boolean = () => true): void { for (const [w, k] of this.kept) if (k.frozen && which(w)) this.kept.delete(w); this.tell(); }
  /** The action was saved, or refused as REQUEST_KEY_REUSED: its next tap is a new action with a new key. */
  delete(what: K): void { this.kept.delete(what); this.tell(); }
  /** Its window was closed (the Bill: its dishes cleared): the keys kept now (or only those `which` picks) belong to a try left behind. */
  leave(which: (what: K) => boolean = () => true): void {
    for (const [w, k] of this.kept) if (which(w)) { k.left = true; k.windowOpen = false; }
  }
  /** True when `what`'s key was kept through a closed window: a save with it may be a new action the database counts as the first. */
  left(what: K): boolean { return this.kept.get(what)?.left ?? false; }
}
