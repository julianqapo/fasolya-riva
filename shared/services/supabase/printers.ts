// shared/services/supabase/printers.ts — the Printers service on the cloud: the printers and their sections through
// list_printers (sorted and paged by the database), changed only through set_menu_printer and remove_menu_printer (RPC
// ONLY RULE). The cloud cannot see a shop's printers: only the local server finds them, so `found` answers null here.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { PrintersDb } from "../printers.ts";
import type { LocalText } from "../text.ts";
import { caller } from "./rpc.ts";

export function supabasePrinters(client: SupabaseClient, onLoginGone: (code: string) => void): PrintersDb {
  const { call } = caller(client, onLoginGone);
  return {
    async page(q) {
      const r = await call<{ rows: { printer_name: string; sections: { id: number; id_menu: number; name: LocalText }[] }[]; total: number;
        unprinted: { id: number; name: LocalText }[] }>("list_printers", { p_sort: q.sort, p_descending: q.descending, p_offset: q.offset });
      return { total: r.total, unprinted: r.unprinted,
        rows: r.rows.map((p) => ({ name: p.printer_name, sections: p.sections.map((x) => ({ id: x.id, idMenu: x.id_menu, name: x.name })) })) };
    },
    // shortcut: always null on the cloud address; the LocalServerAdapter (build order step 5–6) answers the printers it finds
    async found() { return null; },
    async addSection(printer, idMenu) { await call("set_menu_printer", { p_id_menu: idMenu, p_printer_name: printer }); },
    async removeSection(section) { await call("remove_menu_printer", { p_id_menu_printer: section.id }); },
  };
}
