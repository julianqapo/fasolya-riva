// shared/services/supabase/printers.ts — the Printers service on the cloud: the printers and their sections through
// list_printers (sorted and paged by the database), changed only through set_menu_printer and remove_menu_printer (RPC
// ONLY RULE). The cloud cannot see a shop's printers: only the shop PC finds them, so `found` asks the PC itself
// (/printers/v1/found, with the staff login) when the app was opened on its address, and answers null on the cloud.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { FoundPrinter, PrintersDb } from "../printers.ts";
import { DbError, withTimeout } from "../errors.ts";
import type { LocalText } from "../text.ts";
import { caller } from "./rpc.ts";

/** `shopPc`: the shop PC's address and the staff login's token, when the app runs on the PC; none on the cloud. */
export function supabasePrinters(client: SupabaseClient, onLoginGone: (code: string) => void,
  shopPc?: { base: string; token: () => string | null }): PrintersDb {
  const { call } = caller(client, onLoginGone);
  return {
    async page(q) {
      const r = await call<{ rows: { printer_name: string; sections: { id: number; id_menu: number; name: LocalText }[] }[]; total: number;
        unprinted: { id: number; name: LocalText }[] }>("list_printers", { p_sort: q.sort, p_descending: q.descending, p_offset: q.offset });
      return { total: r.total, unprinted: r.unprinted,
        rows: r.rows.map((p) => ({ name: p.printer_name, sections: p.sections.map((x) => ({ id: x.id, idMenu: x.id_menu, name: x.name })) })) };
    },
    async found() {
      if (!shopPc) return null;
      let r: Response;
      try {
        r = await withTimeout(fetch(`${shopPc.base}/printers/v1/found`, { headers: { authorization: `Bearer ${shopPc.token() ?? ""}` } }), 20_000);
      } catch (e) { throw e instanceof DbError ? e : new DbError("OFFLINE"); }
      if (r.status === 401) { onLoginGone("LOGIN_AGAIN"); throw new DbError("LOGIN_AGAIN"); }
      if (!r.ok) throw new DbError("UNKNOWN");
      return await r.json() as FoundPrinter[];
    },
    async addSection(printer, idMenu) { await call("set_menu_printer", { p_id_menu: idMenu, p_printer_name: printer }); },
    async removeSection(section) { await call("remove_menu_printer", { p_id_menu_printer: section.id }); },
    async problems() {
      const r = await call<{ total: number; bills: { id_reservation: number; place: number | null; order_type: string; since: string }[] }>("list_print_problems", {});
      return { total: Number(r.total), bills: r.bills.map((b) => ({ idReservation: Number(b.id_reservation), place: b.place, orderType: b.order_type, since: new Date(b.since) })) };
    },
  };
}
