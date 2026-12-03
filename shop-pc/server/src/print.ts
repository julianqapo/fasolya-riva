// shop-pc/server/src/print.ts — the print worker (CLAUDE.md section 2, Printing; sql/RULES.md PRINT TICKET RULE): ONE ticket
// per bill and per printer, printed first and marked second.
//   - It reads what waits (list_print_jobs on a hybrid PC's own database, list_print_jobs_cloud in cloud mode), draws each
//     bill's lines for each of their printers as one ticket (ticket.ts) and sends it (printers.ts).
//   - A line is marked printed (one mark_lines_printed call per bill) only once every printer of its menu section took its
//     ticket; a printer that took it is remembered, so a retry after another printer failed never prints it there twice.
//   - A failed printer (paper out, off) leaves its lines unmarked: they print on the next round, and every staff screen says
//     "Printer problem" after a minute (list_print_problems). A line cancelled before it printed is only marked.
//   - The only duplicate possible: a crash between "printer took it" and "marked" prints that ticket once more after the
//     restart, which is better than a lost ticket.
//   - It runs every 5 seconds and at once when the database says an order line changed (live.ts wake-up).
import { drawTicket, escpos, type Ticket, type TicketLine } from "./ticket.ts";
import { send as sendToPrinter } from "./printers.ts";

type JobLine = TicketLine & { printers: string[] };
type Job = Omit<Ticket, "lines"> & { id_reservation: number; lines: JobLine[] };
export type PrintSource = { jobs(): Promise<Job[]>; mark(ids: number[]): Promise<unknown> };

export function startPrinting(opts: { source: PrintSource; width?: number; sleepMs?: number; log?: (m: string) => void;
  /** the business's time zone for the ticket's time (zone.ts); required, so no caller prints the computer's own hour by mistake */
  zone: () => Promise<string | null>;
  send?: (printer: string, bytes: Buffer) => Promise<void>;
  /** line → the printers that already took its ticket. The same one goes to the cloud's worker after the move back to the
   *  cloud: a ticket printed while the business was locked could not be marked, and would print again from the cloud */
  took?: Map<number, Set<string>> }) {
  const say = opts.log ?? ((m: string) => console.log(`print: ${m}`));
  const send = opts.send ?? sendToPrinter;
  const tookIt = opts.took ?? new Map<number, Set<string>>();   // this run only
  let stopped = false, wakeUp: (() => void) | null = null;
  const sleep = (ms: number) => new Promise<void>((resolve) => {
    const t = setTimeout(() => { wakeUp = null; resolve(); }, ms);
    wakeUp = () => { clearTimeout(t); wakeUp = null; resolve(); };
  });

  /** One round: every waiting bill, every printer; returns how many tickets failed. Each printer works through its own
   *  tickets at the same time as the others, and one that fails is not tried again this round. Why: a printer out of paper
   *  takes 10 seconds to fail each ticket; one after another, the kitchen's tickets would wait behind the bar's. */
  async function round(): Promise<number> {
    let failed = 0;
    const jobs = await opts.source.jobs();
    const queue = new Map<string, { job: Job; lines: JobLine[] }[]>();   // printer → its tickets, oldest bill first
    for (const job of jobs) {
      for (const printer of new Set(job.lines.filter((l) => !l.cancelled).flatMap((l) => l.printers))) {
        const lines = job.lines.filter((l) => !l.cancelled && l.printers.includes(printer) && !tookIt.get(l.id)?.has(printer));
        if (lines.length) queue.set(printer, [...(queue.get(printer) ?? []), { job, lines }]);
      }
    }
    const zone = queue.size ? await opts.zone().catch(() => null) ?? undefined : undefined;
    await Promise.all([...queue].map(async ([printer, tickets]) => {
      for (const [i, { job, lines }] of tickets.entries()) {
        try {
          await send(printer, escpos(drawTicket({ place: job.place, order_type: job.order_type, lines }, { width: opts.width, zone })));
          for (const l of lines) tookIt.set(l.id, (tookIt.get(l.id) ?? new Set()).add(printer));
        } catch (e) {
          failed += tickets.length - i;
          say(`${printer} did not take the ticket of bill ${job.id_reservation}: ${(e as Error).message}; its other ${tickets.length - i - 1} wait for the next round`);
          return;
        }
      }
    }));
    for (const job of jobs) {
      // marked once every printer of its section took it; a cancelled line only marked; a line with no printer never
      // comes (fn_print_jobs lists only lines a printer prints, 0201), but if it did it would stay
      const done = job.lines.filter((l) => l.cancelled || (l.printers.length > 0 && l.printers.every((p) => tookIt.get(l.id)?.has(p))))
        .map((l) => l.id);
      if (done.length) {
        await opts.source.mark(done);
        for (const id of done) tookIt.delete(id);
      }
    }
    return failed;
  }

  const done = (async () => {
    while (!stopped) {
      try { await round(); } catch (e) { say(`waiting: ${(e as Error).message}`); }
      if (!stopped) await sleep(opts.sleepMs ?? 5_000);
    }
  })();

  return {
    /** An order line changed (the database's wake-up): print now instead of at the next round. */
    wake() { wakeUp?.(); },
    async stop() { stopped = true; wakeUp?.(); await done; },
  };
}

export type Printing = ReturnType<typeof startPrinting>;
