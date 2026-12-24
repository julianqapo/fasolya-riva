// shop-pc/server/src/printing/print.ts — the print worker (CLAUDE.md section 2, Printing; sql/RULES.md PRINT TICKET RULE): ONE ticket
// per bill and per printer, printed first and marked second.
//   - It reads what waits (list_print_jobs on a hybrid PC's own database, list_print_jobs_cloud in cloud mode), draws each
//     bill's lines for each of their printers as one ticket, as wide as that printer's paper (ticket.ts), and sends it
//     (printers.ts, which finds the printer by its factory number).
//   - A line is marked printed (one mark_lines_printed call per bill) only once every printer of its menu section took its
//     ticket; a printer that took it is remembered, so a retry after another printer failed never prints it there twice.
//   - A failed printer (paper out, off) leaves its lines unmarked: they print on the next round, and every staff screen says
//     "Printer problem" after a minute (list_print_problems). A line cancelled before it printed is only marked.
//   - A line cancelled after a printer took its ticket but before it could be marked (the mark failed: the internet dropped)
//     comes back listed as "cancelled before it printed", since the database never learned it printed. The worker knows
//     better (tookIt): each printer that took it gets a "Cancelled" ticket first, and only then is the line marked
//     (2026-12-23). Why: the kitchen held table 5's burger ticket, the waiter cancelled it, nothing printed, and it was cooked.
//   - Each bill is marked as soon as its own printers took it, while the other printers still work. The only duplicates
//     possible: a crash between "printer took it" and "marked" prints that ticket once more after the restart, and so may a
//     printer whose paper ends halfway through a ticket; both are better than a lost ticket. Why not marked at the end of the
//     round: the bar's printer was off, the power went out while the program waited for it, and the 19 tickets
//     the kitchen had already printed came out again.
//   - After the tickets, the bills printer's bills and receipts (BILL PRINT RULE, bill.ts): what waits (list_bill_prints, or
//     list_bill_prints_cloud), oldest first, each cleared (mark_bill_printed) once the printer took it, by the time it waited
//     since, so one asked again meanwhile prints again. After the tickets, never beside them: the bills printer may also be the
//     kitchen's, and two papers sent to one printer at once would come out mixed. One the printer took but that could not be
//     cleared is remembered and only cleared next round, never printed twice.
//   - Each printer takes its own 20 oldest tickets a round. Why its own: the 20 oldest bills of all printers together were
//     taken before, so 20 bills stuck on the bar's empty printer held back every later bill of the kitchen.
//   - It looks at once when an order line changed (live.ts, or the cloud's live message), also one that came during a round, and
//     again after a pause in case a message was lost: 5 seconds on a hybrid PC, a minute when it asks the cloud (lifecycle.ts);
//     never more than 5 seconds after a look that found something, since a ticket may have failed or wait for the next
//     round. Why a minute: every 5 seconds was 518,000 requests a month per shop.
import { jobFailed } from "../tablets/guard.ts";
import { dotsOf, drawTicket, escpos, type Ticket, type TicketLine } from "./ticket.ts";
import { billWords, ticketWords } from "../business-types/index.ts";
import { drawBill, type BillPrint } from "./bill.ts";

/** print_cancelled: the business's "Print cancelled dishes" switch on this printer (fn_print_jobs, 0405); not said: on */
type JobPrinter = { hardware_id: string; name: string; paper_mm: number; print_cancelled?: boolean };
type JobLine = TicketLine & { printers: JobPrinter[] };
type Job = Omit<Ticket, "lines"> & { id_reservation: number; lines: JobLine[] };
export type BillPrints = { printer: JobPrinter | null; bills: BillPrint[] };
export type PrintSource = { jobs(): Promise<Job[]>; mark(ids: number[]): Promise<unknown>;
  /** the bills and receipts that wait for the bills printer (fn_bill_prints) */
  bills(): Promise<BillPrints>;
  /** the bills printer took it: it no longer waits (mark_bill_printed), unless it was asked again since */
  markBill(id: number, since: string): Promise<unknown> };

const PER_ROUND = 20;    // tickets a printer prints before the list is read again (a line cancelled meanwhile prints nothing)
const BUSY_MS = 5_000;   // the pause while something waited to print, and always on a PC that asks its own database

export function startPrinting(opts: { source: PrintSource; log?: (m: string) => void;
  /** the pause while nothing waits to print */
  sleepMs?: number;
  /** the business's time zone for the ticket's time (zone.ts); required, so no caller prints the computer's own hour by mistake */
  zone: () => Promise<string | null>;
  /** the business's type, for the ticket's words (business-types/); required, so no caller prints another type's words by
   *  mistake. Null: not known yet (the restaurant's words) */
  type: () => string | null;
  /** prints the bytes on the printer with this hardware id (printers.ts) */
  send: (hardwareId: string, bytes: Buffer) => Promise<void>;
  /** line → the printers (hardware ids) that already took its ticket. The same one goes to the cloud's worker after the move back to the
   *  cloud: a ticket printed while the business was locked could not be marked, and would print again from the cloud */
  took?: Map<number, Set<string>> }) {
  const say = opts.log ?? ((m: string) => console.log(`print: ${m}`));
  const tookIt = opts.took ?? new Map<number, Set<string>>();   // this run only
  const toldCancel = new Map<number, Set<string>>();   // line → the printers that got its "Cancelled" ticket for a ticket they took unmarked
  const billTaken = new Set<string>();   // "bill@since" the bills printer took but that is not cleared yet
  let stopped = false, asked = false, wakeUp: (() => void) | null = null;
  const sleep = (ms: number) => new Promise<void>((resolve) => {
    const t = setTimeout(() => { wakeUp = null; resolve(); }, ms);
    wakeUp = () => { clearTimeout(t); wakeUp = null; resolve(); };
  });

  /** One round: every waiting bill, every printer; returns how many bills waited. Each printer works through its own
   *  tickets at the same time as the others, and one that fails is not tried again this round. Why: a printer out of paper
   *  takes 10 seconds to fail each ticket; one after another, the kitchen's tickets would wait behind the bar's. */
  async function round(): Promise<number> {
    const jobs = await opts.source.jobs();
    // printer → its tickets, oldest bill first; a bill's dishes cancelled after they printed go on a ticket of their own, headed
    // "Cancelled" (CANCEL TICKET RULE, 0337), after its new dishes
    const queue = new Map<string, { printer: JobPrinter; tickets: { job: Job; lines: JobLine[]; cancelled: boolean; late: boolean }[] }>();
    for (const job of jobs) {
      for (const [id, printer] of new Map(job.lines.filter((l) => !l.cancelled).flatMap((l) => l.printers.map((p) => [p.hardware_id, p])))) {
        for (const cancelled of [false, true]) {
          const lines = job.lines.filter((l) => !l.cancelled && Boolean(l.cancel_ticket) === cancelled && l.printers.some((p) => p.hardware_id === id)
            && !tookIt.get(l.id)?.has(id));
          if (lines.length) queue.set(id, { printer, tickets: [...(queue.get(id)?.tickets ?? []), { job, lines, cancelled, late: false }] });
        }
      }
      // cancelled while its ticket, already on a printer, was not marked yet: a "Cancelled" ticket for each printer that took it
      for (const id of new Set(job.lines.filter((l) => l.cancelled).flatMap((l) => [...(tookIt.get(l.id) ?? [])]))) {
        const lines = job.lines.filter((l) => l.cancelled && tookIt.get(l.id)?.has(id) && !toldCancel.get(l.id)?.has(id));
        const printer = lines.flatMap((l) => l.printers).find((p) => p.hardware_id === id);
        // a printer no longer on the section's list cannot be drawn for (no paper width), and one with "Print cancelled
        // dishes" off prints none (CANCEL TICKET RULE): both count as told
        if (!printer || printer.print_cancelled === false) { for (const l of lines) toldCancel.set(l.id, (toldCancel.get(l.id) ?? new Set()).add(id)); continue; }
        if (lines.length) queue.set(id, { printer, tickets: [...(queue.get(id)?.tickets ?? []), { job, lines, cancelled: true, late: true }] });
      }
    }
    const zone = queue.size ? await opts.zone().catch(() => null) ?? undefined : undefined;
    // A line is marked once every printer of its section took it; a cancelled line only marked, once every printer that had
    // taken its ticket got the "Cancelled" one; a line with no printer never
    // comes (fn_print_jobs lists only lines a printer prints, 0201), but if it did it would stay. A "cancelled" ticket with no
    // printer left (the switch turned off while it waited, 0337) is only marked: nobody prints it any more.
    const marking = new Set<number>();
    const mark = async (job: Job) => {
      const ids = job.lines.filter((l) => !marking.has(l.id)
        && ((l.cancelled && [...(tookIt.get(l.id) ?? [])].every((p) => toldCancel.get(l.id)?.has(p))) || (l.cancel_ticket && l.printers.length === 0)
            || (!l.cancelled && l.printers.length > 0 && l.printers.every((p) => tookIt.get(l.id)?.has(p.hardware_id))))).map((l) => l.id);
      if (!ids.length) return;
      for (const id of ids) marking.add(id);
      try { await opts.source.mark(ids); } catch (e) { for (const id of ids) marking.delete(id); throw e; }
      for (const id of ids) { tookIt.delete(id); toldCancel.delete(id); }
    };
    const marks: Promise<void>[] = [];   // beside the printing: a slow cloud never holds up the next ticket
    await Promise.all([...queue].map(async ([id, { printer, tickets }]) => {
      for (const [i, { job, lines, cancelled, late }] of tickets.slice(0, PER_ROUND).entries()) {
        if (stopped) return;             // the program ends: what is left prints after the restart
        try {
          await opts.send(id, escpos(drawTicket({ place: job.place, order_type: job.order_type, lines, cancelled }, { width: dotsOf(printer.paper_mm), zone, words: ticketWords(opts.type()) })));
          const took = late ? toldCancel : tookIt;
          for (const l of lines) took.set(l.id, (took.get(l.id) ?? new Set()).add(id));
        } catch (e) {
          say(`${printer.name} did not take the ticket of bill ${job.id_reservation}: ${(e as Error).message}; its other ${tickets.length - i - 1} wait for the next round`);
          return;
        }
        marks.push(mark(job).catch(() => undefined));   // not marked: tried once more below, which says why
      }
    }));
    await Promise.all(marks);
    for (const job of jobs) await mark(job);
    return jobs.length + await bills();
  }

  /** The bills printer's round, after the tickets: returns how many waited. A printer that fails stops this round; the rest
   *  print on the next one, and staff see "Printer problem" after a minute (list_print_problems). */
  async function bills(): Promise<number> {
    const { printer, bills } = await opts.source.bills();
    if (!printer || !bills.length) return 0;
    const zone = await opts.zone().catch(() => null) ?? undefined;
    for (const [i, b] of bills.entries()) {
      if (stopped) break;
      const key = `${b.id_reservation}@${b.since}`;
      if (!billTaken.has(key)) {
        try {
          await opts.send(printer.hardware_id, escpos(drawBill(b, { width: dotsOf(printer.paper_mm), zone, words: billWords(opts.type()) })));
        } catch (e) {
          say(`${printer.name} did not take the ticket of bill ${b.id_reservation} (its ${b.kind}): ${(e as Error).message}; its other ${bills.length - i - 1} wait for the next round`);
          break;
        }
        billTaken.add(key);
      }
      // not cleared: it stays taken here and is cleared on the next round, never printed again
      await opts.source.markBill(b.id_reservation, b.since).then(() => billTaken.delete(key), (e) => jobFailed(say, "clearing a printed bill", e));
    }
    return bills.length;
  }

  const done = (async () => {
    while (!stopped) {
      asked = false;
      let waited = 1;   // a round that did not finish counts as one that found something
      try { waited = await round(); } catch (e) { jobFailed(say, "printing", e); }
      // woken during the round: its order came after this round read what waits, so look again at once
      const pause = opts.sleepMs ?? BUSY_MS;
      if (!stopped && !asked) await sleep(waited ? Math.min(pause, BUSY_MS) : pause);
    }
  })();

  return {
    /** An order line changed: look now, or right after the round under way. */
    wake() { asked = true; wakeUp?.(); },
    async stop() { stopped = true; wakeUp?.(); await done; },
  };
}

export type Printing = ReturnType<typeof startPrinting>;
