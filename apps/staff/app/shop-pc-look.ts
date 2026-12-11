// apps/staff/app/shop-pc-look.ts — how soon a tablet asks the shop PC again (shop-pc-move.tsx's one shared poll), as a plain
// rule so shop-pc-look.test.ts tries it. Every 15 seconds when all is well; every 3 during a move back to the cloud, or once
// the PC missed an answer, so "The shop PC cannot be reached" comes within seconds (2 misses) and leaves as soon as it answers.
// Why: at 15 seconds and two misses, a waiter's taps failed for up to 30 seconds, each with its own toast, before the screen
// said why (owner, 2026-12-10).
export const LOOK_CALM_MS = 15_000;
export const LOOK_SOON_MS = 3_000;
/** Misses in a row before the "cannot be reached" screen shows: one lost answer is not an outage. */
export const MISSES_SHOWN = 2;

export const nextLookMs = (moving: boolean, fails: number): number => (moving || fails > 0 ? LOOK_SOON_MS : LOOK_CALM_MS);
