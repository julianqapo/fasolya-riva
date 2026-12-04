// shared/services/supabase/live.ts — live updates after a lost connection (both apps), and the staff app's own: hears that a table changed (REALTIME RULE, sql/RULES.md); the
// screen then reads again through RLS. Used by bills.ts and online-orders.ts.
import type { RealtimeChannel, SupabaseClient } from "@supabase/supabase-js";

/** For a channel's subscribe(): calls onChange when the connection was lost and came back, since changes may have been missed
 *  (Resync, CLAUDE.md section 2); never at the first join, the screen has just read. Example: the kitchen's tablet lost the Wi-Fi for
 *  a minute; table 5's order came meanwhile and showed only with the next order.
 *  onClosed: the server closed the channel itself. The library joins again after a lost connection, never after that. */
export function onReturn(onChange: () => void, onClosed?: () => void): (status: string) => void {
  let joined = false;
  return (status) => { if (status === "SUBSCRIBED") { if (joined) onChange(); joined = true; } else if (status === "CLOSED") onClosed?.(); };
}

/** Calls onChange on every change of these tables of the login's business, and when a lost connection came back. Returns the way to stop.
 *  The login is sent first, then the join. Why: a screen opened right after the login joined without it, and the cloud kept the
 *  tablet as a stranger. Example: Adam's restaurant sold a burger, and Sara's tablet at Riva read its bills again (owner, 2026-12-02). */
export function watchTables(client: SupabaseClient, name: string, tables: string[], onChange: () => void, rejoinMs = 5_000): () => void {
  let channel: RealtimeChannel | null = null, stopped = false, waiting: ReturnType<typeof setTimeout> | undefined;
  const status = onReturn(onChange, () => { if (!stopped) waiting = setTimeout(join, rejoinMs); });
  const join = () => void client.realtime.setAuth().then(() => {
    if (stopped) return;
    channel = client.channel(`${name}-${Math.random().toString(36).slice(2)}`);
    for (const table of tables) channel.on("postgres_changes", { event: "*", schema: "public", table }, () => onChange());
    channel.subscribe(status);
  });
  join();
  return () => { stopped = true; clearTimeout(waiting); if (channel) void client.removeChannel(channel); };
}
