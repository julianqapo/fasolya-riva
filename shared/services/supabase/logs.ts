// shared/services/supabase/logs.ts — the change history on the cloud: the Change history table through list_logs (sorted
// and paged by the database), and the Dashboard's latest log rows; both give each login exactly the rows the LOG READ RULE
// allows (list_logs itself, the log_staff_read policy), with who made them.
import type { SupabaseClient } from "@supabase/supabase-js";
import type { LogAction, LogsDb } from "../logs.ts";
import { caller } from "./rpc.ts";
import { allPages, PAGE } from "./pages.ts";

type Who = { username: string | null; is_admin: boolean };
const one = <T,>(v: T | T[] | null): T | null => (Array.isArray(v) ? v[0] ?? null : v);

export function supabaseLogs(client: SupabaseClient, onLoginGone: (code: string) => void): LogsDb {
  const { call, rows } = caller(client, onLoginGone);
  return {
    async list(q) {
      type Row = { id: number; table_name: string; record_id: number | null; action: LogAction; details: Record<string, unknown> | null;
        id_staff: number | null; created_at: string; staff: Who | Who[] | null };
      const data: Row[] = [];
      let before = q.before;
      while (data.length < q.limit) {
        const want = Math.min(PAGE, q.limit - data.length);
        let query = client.from("log").select("id, table_name, record_id, action, details, id_staff, created_at, staff:staff!log_staff_fkey(username, is_admin)")
          .order("id", { ascending: false }).limit(want);
        if (q.from) query = query.gte("created_at", q.from.toISOString());
        if (q.who === "system") query = query.is("id_staff", null);
        else if (q.who !== null) query = query.eq("id_staff", q.who);
        if (q.table) query = query.eq("table_name", q.table);
        if (before !== null) query = query.lt("id", before);
        const page = await rows<Row[]>(query);
        data.push(...page);
        if (page.length < want) break;
        before = page[page.length - 1].id;
      }
      return data.map((r) => {
        const s = one(r.staff);
        return { id: r.id, table: r.table_name, recordId: r.record_id, action: r.action, details: r.details ?? {}, at: new Date(r.created_at),
          who: { id: r.id_staff, name: s?.username || null, isOwner: s?.is_admin ?? false } };
      });
    },
    async page(q) {
      const r = await call<{ rows: { id: number; table_name: string; record_id: number | null; action: LogAction; details: Record<string, unknown> | null;
        id_staff: number | null; username: string | null; is_owner: boolean | null; created_at: string }[]; total: number }>("list_logs",
        { p_period: q.period, p_id_staff: q.who, p_sort: q.sort, p_descending: q.descending, p_offset: q.offset });
      return { total: r.total, rows: r.rows.map((x) => ({ id: x.id, table: x.table_name, recordId: x.record_id, action: x.action, details: x.details ?? {},
        at: new Date(x.created_at), who: { id: x.id_staff, name: x.username || null, isOwner: x.is_owner ?? false } })) };
    },
    async people() {
      const data = await allPages((from) => rows<{ id: number; username: string | null; is_admin: boolean }[]>(
        client.from("staff").select("id, username, is_admin").order("id").range(from, from + PAGE - 1)));
      return data.map((s) => ({ id: s.id, name: s.username ?? "", isOwner: s.is_admin }));
    },
  };
}
