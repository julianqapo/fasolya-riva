// apps/staff/app/(shared)/corrections/corrections.pin.ts — Corrections: which closed bill the page reads and saves on. A
// window opened for a bill (Money back, Items back, fix a payment) keeps that bill's id; while it is open, that bill is the
// one read and saved on, whatever the list behind it shows by then (ONE RECORD, ITS OWN ANSWER, CLAUDE.md section 9).

/** The bill to read and save on: the open window's own bill, else the one the page shows (the one tapped, or the first). */
export const billShown = (win: object | null, onPage: number | null): number | null =>
  win && "bill" in win && typeof win.bill === "number" ? win.bill : onPage;
