// apps/staff/app/(shared)/corrections/corrections.items.ts — Corrections, Items back: the −/+ count of one item
// (return_items). No JSX, no services, so its test runs in node.

/** The count after one tap of + (way 1) or − (way −1): one at a time, never below 0 nor above what was sold, so the last
 *  step of an item sold by weight is what is left of it. Rounded to the 3 decimals the database keeps.
 *  Why: + always added 1, so 0.5 kg of nuts went 0 → 1 and the database refused it (INVALID_VALUE), and 1.5 kg went
 *  1 → 2: an item sold by weight could never be given back whole (2026-12-15). Example: 1.5 kg goes 0 → 1 → 1.5, and
 *  back 1.5 → 0.5 → 0. */
export function backStep(count: number, sold: number, way: 1 | -1): number {
  return Math.round(Math.min(sold, Math.max(0, count + way)) * 1000) / 1000;
}
