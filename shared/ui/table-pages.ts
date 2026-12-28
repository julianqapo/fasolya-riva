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

/** The list read again from the top, as many rows as the screen held (`want`), 50 at a time, each row once (joinPage). For a
 *  quiet read again (after a change, or when the page comes back: apps/staff/app/on-return.ts), so the person keeps their
 *  place instead of dropping back to the first 50. */
export async function readKeeping<R extends { id: unknown }, P extends { rows: R[]; total: number }>(
  ask: (offset: number) => Promise<P>, want: number): Promise<P> {
  let p = await ask(0);
  while (p.rows.length < Math.min(want, p.total)) {
    const next = await ask(p.rows.length);
    if (next.rows.length === 0) break;
    p = joinPage(p.rows, next);
  }
  return p;
}

/** A quiet read again (`page`, read from the top while `had` rows were on screen) with the rows the next 50 joined to the
 *  screen while it ran (`now`, what the screen holds when it answers) kept after it, each row once. Why: a save's read
 *  again and a scroll at the same moment: the scroll put rows 51-100 on screen, then the read again put back the 50 it
 *  was asked for, and the list jumped back. A list that shrank (`now` no longer than `had`) is the read again as it is. */
export function keepJoined<R extends { id: unknown }, P extends { rows: R[]; total?: number }>(page: P, now: R[], had: number): P {
  if (now.length <= had) return page;
  const seen = new Set(page.rows.map((r) => r.id));
  const rows = [...page.rows, ...now.slice(had).filter((r) => !seen.has(r.id))];
  return typeof page.total === "number" ? { ...page, rows, total: Math.max(page.total, rows.length) } : { ...page, rows };
}
