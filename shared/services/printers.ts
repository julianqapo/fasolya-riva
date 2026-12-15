// shared/services/printers.ts — what the Printers page needs (sql/RULES.md: PRINTER RULE): the printers the business named
// (printer: its name and paper width) with the sections each prints (menu_printer), the sections no printer prints, and
// the functions that change them (set_printer, remove_printer, set_menu_printer, remove_menu_printer; permission
// manage_printers). The printers the shop computer finds, and a test print on one, come from the shop computer, not the
// database. Why a hardware id and never an address: the router gives a printer a new address, its factory number stays.
import type { LocalText } from "./text.ts";

/** How a printer is connected: network (cable or Wi-Fi to the router), usb (plugged into the shop computer). */
export type PrinterConnection = "network" | "usb";
/** The paper's width in millimetres. */
export type PaperMm = 58 | 80;
/** A section a printer prints: `id` is the menu_printer row (what removing it takes). */
export type PrinterSection = { id: number; idMenu: number; name: LocalText };
/** A printer the business named; `printsBills`: the one printer that prints the bill when it is asked for and the receipt
 *  when it closes (sql/RULES.md: BILL PRINT RULE). */
export type Printer = { id: number; hardwareId: string; connection: PrinterConnection; name: string; paperMm: PaperMm; printsBills: boolean;
  sections: PrinterSection[] };
/** A printer the shop computer finds: its hardware id, how it is connected, and its brand and model when it says them. */
export type FoundPrinter = { id: string; connection: PrinterConnection; model: string | null };

export type PrinterSort = "name" | "sections";
export type PrinterQuery = { sort: PrinterSort; descending: boolean; offset: number };
/** One page: up to 50 printers, how many there are, the sections no printer prints, and the business's one "Print cancelled
 *  dishes" switch (CANCEL TICKET RULE, 0337: on unless a printer has it off). */
export type PrinterPage = { rows: Printer[]; total: number; unprinted: { id: number; name: LocalText }[]; printCancelled: boolean };

export interface PrintersDb {
  /** One page of the Printers table, sorted and counted by the database (list_printers, TABLE READ RULE). Errors: INVALID_VALUE. */
  page(q: PrinterQuery): Promise<PrinterPage>;
  /** The printers the shop computer finds now, or null when this device does not reach a shop computer (the cloud
   *  address: only the local server can look for printers). Takes a few seconds. Errors: LOGIN_AGAIN,
   *  CLOUD_UNREACHABLE (cloud mode: the PC cannot ask whether this person is still active), TIMEOUT, OFFLINE. */
  found(): Promise<FoundPrinter[] | null>;
  /** The printer prints `name` in big letters with `text` under it, so staff see which one it is. Only where found() is
   *  not null. Errors: PRINTER_NOT_REACHED (off, no paper, gone), NO_PERMISSION
   *  (manage_printers), INVALID_VALUE, CLOUD_UNREACHABLE, LOGIN_AGAIN, TIMEOUT, OFFLINE. */
  test(printer: { hardwareId: string; name: string; text: string; paperMm: PaperMm }): Promise<void>;
  /** Names a printer found, or changes the name and paper of one already named; `printsBills` true makes it the bills
   *  printer (the one before stops), false stops it, left out keeps what it was. Errors: NO_PERMISSION, INVALID_VALUE,
   *  PRINTER_NAME_TAKEN. */
  save(hardwareId: string, name: string, paperMm: PaperMm, printsBills?: boolean): Promise<void>;
  /** The business's one "Print cancelled dishes" switch (set_print_cancelled, CANCEL TICKET RULE): on, a dish cancelled after its
   *  ticket printed prints a "cancelled" ticket on its section's printers; it sets every printer at once. Errors: NO_PERMISSION,
   *  INVALID_VALUE. */
  setPrintCancelled(on: boolean): Promise<void>;
  /** Forgets a printer: its name and every section it prints, in one step. Errors: NO_PERMISSION, NOT_FOUND. */
  forget(id: number): Promise<void>;
  /** The printer prints this section from now on. Errors: NO_PERMISSION, NOT_FOUND (a section or printer removed). */
  addSection(idPrinter: number, idMenu: number): Promise<void>;
  /** The printer stops printing this section. Errors: NO_PERMISSION, NOT_FOUND (already stopped on another device). */
  removeSection(section: PrinterSection): Promise<void>;
  /** "Printer problem": the bills with a line not printed a minute after it was sent, whose section has a printer, and
   *  the bills and receipts the bills printer has not printed a minute after they were asked for (list_print_problems),
   *  at most 5, oldest first. Errors: LOGIN_AGAIN, STAFF_INACTIVE. */
  problems(): Promise<PrintProblems>;
}

/** `what`: an order's dishes (kitchen or bar), the bill asked for, or the receipt of a paid bill. */
export type PrintProblems = { total: number; bills: { idReservation: number; place: number | null; orderType: string; since: Date;
  what: "order" | "bill" | "receipt" }[] };
