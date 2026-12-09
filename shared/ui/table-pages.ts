// shared/ui/table-pages.ts — joining the pages of a table read 50 at a time (STRICT SCREEN RULES 18, TABLE READ RULE),
// used by every staff page whose table loads more as the person scrolls or reloads after a change.

/** The next page joined to the rows already held, each row once (by id). Why: two page reads are two moments; a row
 *  that moved between them (a sale on another tablet re-sorting "Left") came back in both and showed twice (owner,
 *  2026-12-08). A page that brings no new row sets `total` to what is held, so the table says everything is loaded and
 *  never asks for the same page again and again; the next reload counts again. */
export function joinPage<R extends { id: unknown }, P extends { rows: R[]; total: number }>(held: R[], next: P): P {
  const seen = new Set(held.map((r) => r.id));
  const fresh = next.rows.filter((r) => !seen.has(r.id));
  return { ...next, rows: [...held, ...fresh], total: fresh.length ? next.total : held.length };
}
