// shared/services/supabase/live.ts — the staff app's live updates: hears that a table changed (REALTIME RULE, sql/RULES.md); the
// screen then reads again through RLS. Used by bills.ts and online-orders.ts.
import type { RealtimeChannel, SupabaseClient } from "@supabase/supabase-js";

/** Calls onChange on every change of these tables of the login's business. Returns the way to stop.
 *  Also after the connection was lost and came back, since changes may have been missed (Resync, CLAUDE.md section 2). Example:
 *  the kitchen's tablet lost the Wi-Fi for a minute; table 5's order came meanwhile and showed only with the next order.
 *  The login is sent first, then the join. Why: a screen opened right after the login joined without it, and the cloud kept the
 *  tablet as a stranger. Example: Adam's restaurant sold a burger, and Sara's tablet at Riva read its bills again (owner, 2026-12-02). */
export function watchTables(client: SupabaseClient, name: string, tables: string[], onChange: () => void): () => void {
  let channel: RealtimeChannel | null = null, stopped = false;
  void client.realtime.setAuth().then(() => {
    if (stopped) return;
    channel = client.channel(`${name}-${Math.random().toString(36).slice(2)}`);
    for (const table of tables) channel.on("postgres_changes", { event: "*", schema: "public", table }, () => onChange());
    let joined = false;
    channel.subscribe((status) => { if (status === "SUBSCRIBED") { if (joined) onChange(); joined = true; } });
  });
  return () => { stopped = true; if (channel) void client.removeChannel(channel); };
}
