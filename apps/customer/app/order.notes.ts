// apps/customer/app/order.notes.ts — the basket being built on a place's menu and each dish's note for the kitchen ("no
// onions"), as plain TypeScript so a test reads it without a browser (order.logic.ts keeps them on the device).

/** The basket: dish id → how many. */
export type Basket = Record<number, number>;
/** A note for the kitchen on a dish of the basket: dish id → the note ("no onions"), one note for all of that dish. */
export type Notes = Record<number, string>;
/** A note is at most 200 characters, as the waiter's note on the staff Bill (the database allows 500). */
export const NOTE_MAX = 200;

/** The notes kept after the basket changed: a dish that left the order takes its note with it, and a note is trimmed and
 *  at most NOTE_MAX long; an empty one is no note. Why: a note left for a dish no longer ordered would come back, unasked,
 *  the next time the customer adds that dish. */
export function notesFor(basket: Basket, notes: Notes): Notes {
  return Object.fromEntries(Object.entries(notes).map(([id, n]) => [id, n.trim().slice(0, NOTE_MAX)] as const)
    .filter(([id, n]) => n && (basket[Number(id)] ?? 0) > 0));
}

