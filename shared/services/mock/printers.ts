// shared/services/mock/printers.ts — pretend printers, so the Printers page's logic can be tested with no database
// (CLAUDE.md section 5). It answers like the database functions: a section is set once per printer, removing one that is
// gone is NOT_FOUND, and a printer with no section left is no longer listed; the shop computer finds two printers.
import { DbError } from "../errors.ts";
import { printerPage, type FoundPrinter, type Printer, type PrintersDb } from "../printers.ts";

export function mockPrinters({ delayMs = 0, shopComputer = true }: { delayMs?: number; shopComputer?: boolean } = {}): PrintersDb {
  const sections = [{ id: 1, name: { en: "Grills", ar: "", syr: "", ku: "" } }, { id: 2, name: { en: "Drinks", ar: "", syr: "", ku: "" } },
    { id: 3, name: { en: "Desserts", ar: "", syr: "", ku: "" } }];
  const rows: { id: number; printer: string; idMenu: number }[] = [{ id: 10, printer: "Kitchen printer", idMenu: 1 }, { id: 11, printer: "Old printer", idMenu: 2 }];
  let seq = 20;
  const found: FoundPrinter[] = [{ name: "Kitchen printer", connection: "network" }, { name: "Cashier printer", connection: "usb" }];
  const wait = <T,>(value: () => T) => new Promise<T>((resolve, reject) => setTimeout(() => { try { resolve(value()); } catch (e) { reject(e); } }, delayMs));
  const printers = (): Printer[] => [...new Set(rows.map((r) => r.printer))].map((name) => ({ name,
    sections: rows.filter((r) => r.printer === name).map((r) => ({ id: r.id, idMenu: r.idMenu, name: sections.find((s) => s.id === r.idMenu)!.name })) }));
  return {
    page: (q) => wait(() => printerPage(printers(), q, sections)),
    found: () => wait(() => (shopComputer ? found.map((f) => ({ ...f })) : null)),
    problems: () => wait(() => ({ total: 0, bills: [] })),
    addSection: (printer, idMenu) => wait(() => {
      if (!sections.some((s) => s.id === idMenu)) throw new DbError("NOT_FOUND");
      if (!printer.trim()) throw new DbError("INVALID_VALUE");
      if (!rows.some((r) => r.printer === printer && r.idMenu === idMenu)) rows.push({ id: ++seq, printer, idMenu });
    }),
    removeSection: (section) => wait(() => {
      const i = rows.findIndex((r) => r.id === section.id);
      if (i < 0) throw new DbError("NOT_FOUND");
      rows.splice(i, 1);
    }),
  };
}
