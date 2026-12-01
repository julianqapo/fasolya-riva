// shared/services/printers.ts — what the Printers page needs: the printers the business has set to print a menu section
// (menu_printer, read through list_printers), the sections no printer prints, and the functions that change them
// (set_menu_printer, remove_menu_printer; permission manage_printers). The printers the shop computer finds (their
// connection and whether it finds them now) come from the local server, not the database. The page knows only this.
import type { LocalText } from "./text.ts";

/** A section a printer prints: `id` is the menu_printer row (what removing it takes). */
export type PrinterSection = { id: number; idMenu: number; name: LocalText };
/** A printer: its name as the shop computer lists it, and the sections it prints. */
export type Printer = { name: string; sections: PrinterSection[] };
/** A printer the shop computer finds: how it is connected (network: cable or Wi-Fi; usb: plugged into the shop computer). */
export type FoundPrinter = { name: string; connection: "network" | "usb" };

export type PrinterSort = "name" | "sections";
export type PrinterQuery = { sort: PrinterSort; descending: boolean; offset: number };
/** One page: up to 50 printers, how many there are, and the sections no printer prints. */
export type PrinterPage = { rows: Printer[]; total: number; unprinted: { id: number; name: LocalText }[] };

/** The page list_printers answers, from every printer: for the pretend service and its tests. */
export function printerPage(all: Printer[], q: PrinterQuery, sections: { id: number; name: LocalText }[]): PrinterPage {
  const shown = all.filter((p) => p.sections.length > 0);
  const sorted = [...shown].sort((a, b) => {
    const c = q.sort === "sections" ? a.sections.length - b.sections.length : 0;
    if (c !== 0) return q.descending ? -c : c;
    const n = a.name.localeCompare(b.name);
    return q.sort === "name" && q.descending ? -n : n;
  });
  return { rows: sorted.slice(q.offset, q.offset + 50), total: shown.length,
    unprinted: sections.filter((s) => !shown.some((p) => p.sections.some((x) => x.idMenu === s.id))) };
}

export interface PrintersDb {
  /** One page of the Printers table, sorted and counted by the database (list_printers, TABLE READ RULE). Errors: INVALID_VALUE. */
  page(q: PrinterQuery): Promise<PrinterPage>;
  /** The printers the shop computer finds now, or null when this device does not reach a shop computer (the cloud
   *  address: only the local server can look for printers). */
  found(): Promise<FoundPrinter[] | null>;
  /** The printer prints this section from now on. Errors: NO_PERMISSION, NOT_FOUND (a section removed), INVALID_VALUE. */
  addSection(printer: string, idMenu: number): Promise<void>;
  /** The printer stops printing this section. Errors: NO_PERMISSION, NOT_FOUND (already stopped on another device). */
  removeSection(section: PrinterSection): Promise<void>;
  /** "Printer problem": the bills with a line not printed a minute after it was sent, whose section has a printer
   *  (list_print_problems), at most 5, oldest first. Errors: LOGIN_AGAIN, STAFF_INACTIVE. */
  problems(): Promise<PrintProblems>;
}

export type PrintProblems = { total: number; bills: { idReservation: number; place: number | null; orderType: string; since: Date }[] };
