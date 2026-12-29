// shared/services/supabase/printers.ts — the Printers service: the printers the business named and their sections through
// list_printers (sorted and paged by the database), changed only through set_printer, remove_printer, set_menu_printer and
// remove_menu_printer (RPC ONLY RULE). The cloud cannot see a shop's printers: only the shop PC finds them and prints a
// test, so `found` and `test` ask the PC itself (/printers/v1/…, with the staff login) when the app was opened on its
// address; on the cloud `found` answers null.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { FoundPrinter, PaperMm, PrintersDb } from "../printers.ts";
import { DbError, heardNoAnswer, withTimeout } from "../errors.ts";
import type { LocalText } from "../text.ts";
import { caller } from "./rpc.ts";

/** The codes the shop PC answers; any other failure is UNKNOWN. */
const PC_CODES = ["INVALID_VALUE", "PRINTER_NOT_REACHED", "NO_PERMISSION", "CLOUD_UNREACHABLE",
  "DATABASE_AWAY", "DATABASE_BUSY", "EMERGENCY_CLOSED", "SERVER_REPLACED", "STAFF_INACTIVE", "LOGIN_AGAIN"];

/** `shopPc`: the shop PC's address and the login's token, when the app runs on the PC; none on the cloud. */
export function supabasePrinters(client: SupabaseClient, onLoginGone: (code: string) => void,
  shopPc?: { base: string; token: () => Promise<string | null> }): PrintersDb {
  const { call } = caller(client, onLoginGone);
  const refusal = async (r: Response) => {
    const code = await r.json().then((x: { code?: string }) => x.code ?? "", () => "");
    if (code === "LOGIN_AGAIN" || code === "STAFF_INACTIVE") onLoginGone(code);
    return new DbError(PC_CODES.includes(code) ? code : "UNKNOWN");
  };
  // one question to the shop PC, with the staff login; 20 s, since looking through the network takes a few
  const ask = async (pc: NonNullable<typeof shopPc>, path: string, body?: unknown): Promise<Response> => {
    let r: Response;
    try {
      r = await withTimeout(fetch(`${pc.base}/printers/v1/${path}`, { method: body ? "POST" : "GET", body: body ? JSON.stringify(body) : undefined,
        headers: { authorization: `Bearer ${await pc.token() ?? ""}`, ...(body ? { "content-type": "application/json" } : {}) } }), 20_000);
    } catch (e) { if (!(e instanceof DbError)) heardNoAnswer(); throw e instanceof DbError ? e : new DbError("OFFLINE"); }
    if (r.status === 401) { onLoginGone("LOGIN_AGAIN"); throw new DbError("LOGIN_AGAIN"); }
    return r;
  };
  return {
    async page(q) {
      const r = await call<{ rows: { id: number; hardware_id: string; name: string; paper_mm: PaperMm; prints_bills: boolean; sections: { id: number; id_menu: number; name: LocalText }[] }[];
        total: number; unprinted: { id: number; name: LocalText }[]; print_cancelled?: boolean }>("list_printers", { p_sort: q.sort, p_descending: q.descending, p_offset: q.offset });
      // a database one version back says nothing of the switch: on, its default (0337)
      return { total: r.total, unprinted: r.unprinted, printCancelled: r.print_cancelled !== false,
        rows: r.rows.map((p) => ({ id: p.id, hardwareId: p.hardware_id, connection: p.hardware_id.startsWith("usb:") ? "usb" : "network", name: p.name,
          paperMm: p.paper_mm, printsBills: p.prints_bills === true, sections: p.sections.map((x) => ({ id: x.id, idMenu: x.id_menu, name: x.name })) })) };
    },
    async found() {
      if (!shopPc) return null;
      const r = await ask(shopPc, "found");
      if (!r.ok) throw await refusal(r);
      return await r.json() as FoundPrinter[];
    },
    async test(p) {
      if (!shopPc) throw new DbError("PRINTER_NOT_REACHED");   // the page offers it only where found() is not null
      const r = await ask(shopPc, "test", { id: p.hardwareId, name: p.name, text: p.text, paper_mm: p.paperMm });
      if (!r.ok) throw await refusal(r);
    },
    async save(hardwareId, name, paperMm, printsBills) {
      await call("set_printer", { p_hardware_id: hardwareId, p_name: name, p_paper_mm: paperMm, ...(printsBills === undefined ? {} : { p_prints_bills: printsBills }) });
    },
    async setPrintCancelled(on) { await call("set_print_cancelled", { p_on: on }); },
    async forget(id) { await call("remove_printer", { p_id_printer: id }); },
    async addSection(idPrinter, idMenu) { await call("set_menu_printer", { p_id_menu: idMenu, p_id_printer: idPrinter }); },
    async removeSection(section) { await call("remove_menu_printer", { p_id_menu_printer: section.id }); },
    async problems() {
      const r = await call<{ total: number; bills: { id_reservation: number; place: number | null; order_type: string; since: string; what: string }[] }>("list_print_problems", {});
      return { total: Number(r.total), bills: r.bills.map((b) => ({ idReservation: Number(b.id_reservation), place: b.place, orderType: b.order_type, since: new Date(b.since),
        what: b.what === "bill" || b.what === "receipt" ? b.what : "order" as const })) };
    },
  };
}
