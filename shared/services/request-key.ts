// shared/services/request-key.ts — a new random request key (REQUEST KEY RULE: "Try again" sends the same key, so an
// action whose reply was lost is never saved twice). A version-4 UUID made with crypto.getRandomValues, never
// crypto.randomUUID: browsers give randomUUID only on padlock (https) pages, and the shop PC's emergency page is plain http
// (CLAUDE.md section 2, Local address and HTTPS, step 5).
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
export class RequestKeys<K = string> {
  private readonly kept = new Map<K, { key: string; left: boolean }>();
  /** The action's key: the one kept since its last try, else a new one. */
  key(what: K): string {
    let k = this.kept.get(what);
    if (!k) { k = { key: newRequestKey(), left: false }; this.kept.set(what, k); }
    return k.key;
  }
  has(what: K): boolean { return this.kept.has(what); }
  /** The action was saved, or refused as REQUEST_KEY_REUSED: its next tap is a new action with a new key. */
  delete(what: K): void { this.kept.delete(what); }
  /** Its window was closed (the Bill: its dishes cleared): the keys kept now (or only those `which` picks) belong to a try left behind. */
  leave(which: (what: K) => boolean = () => true): void {
    for (const [w, k] of this.kept) if (which(w)) k.left = true;
  }
  /** True when `what`'s key was kept through a closed window: a save with it may be a new action the database counts as the first. */
  left(what: K): boolean { return this.kept.get(what)?.left ?? false; }
}
