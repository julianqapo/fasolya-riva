// shared/services/supabase/logs.ts — the Activity log on the cloud: reads log rows (the log_staff_read policy gives each
// login exactly the rows the LOG READ RULE allows) with who made them, newest first, a page at a time.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { LogAction, LogsDb } from "../logs.ts";
import { caller } from "./rpc.ts";

type Who = { username: string | null; is_admin: boolean };
const one = <T,>(v: T | T[] | null): T | null => (Array.isArray(v) ? v[0] ?? null : v);

export function supabaseLogs(client: SupabaseClient, onLoginGone: (code: string) => void): LogsDb {
  const { rows } = caller(client, onLoginGone);
  return {
    async list(q) {
      let query = client.from("log").select("id, table_name, record_id, action, details, id_staff, created_at, staff:staff!log_staff_fkey(username, is_admin)")
        .order("id", { ascending: false }).limit(q.limit);
      if (q.from) query = query.gte("created_at", q.from.toISOString());
      if (q.who === "system") query = query.is("id_staff", null);
      else if (q.who !== null) query = query.eq("id_staff", q.who);
      if (q.table) query = query.eq("table_name", q.table);
      if (q.before !== null) query = query.lt("id", q.before);
      const data = await rows<{ id: number; table_name: string; record_id: number | null; action: LogAction; details: Record<string, unknown> | null;
        id_staff: number | null; created_at: string; staff: Who | Who[] | null }[]>(query);
      return data.map((r) => {
        const s = one(r.staff);
        return { id: r.id, table: r.table_name, recordId: r.record_id, action: r.action, details: r.details ?? {}, at: new Date(r.created_at),
          who: { id: r.id_staff, name: s?.username || null, isOwner: s?.is_admin ?? false } };
      });
    },
    async people() {
      const data = await rows<{ id: number; username: string | null; is_admin: boolean }[]>(client.from("staff").select("id, username, is_admin").order("id"));
      return data.map((s) => ({ id: s.id, name: s.username ?? "", isOwner: s.is_admin }));
    },
  };
}
