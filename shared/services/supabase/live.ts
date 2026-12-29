// shared/services/supabase/live.ts — live updates after a lost connection (both apps), and every Realtime table subscription
// (REALTIME RULE, sql/RULES.md): hears that a table changed; the screen then reads again through RLS. Used by bills.ts,
// bookings.ts, online-orders.ts, and customer.ts.
import type { RealtimeChannel, SupabaseClient } from "@supabase/supabase-js";

/** For a channel's subscribe(): calls onChange when the connection was lost and came back, or if the first join failed/closed
 *  before reaching SUBSCRIBED, since changes may have been missed (Resync, CLAUDE.md section 2); never on a clean first join.
 *  onClosed: the server closed the channel itself. The library joins again after a lost connection, never after that. */
export function onReturn(onChange: () => void, onClosed?: () => void): (status: string) => void {
  let needsSync = false;
  return (status) => {
    if (status === "SUBSCRIBED") {
      if (needsSync) onChange();
      needsSync = true;
    } else if (status === "CLOSED") {
      needsSync = true;
      onClosed?.();
    } else if (status === "CHANNEL_ERROR" || status === "TIMED_OUT") {
      needsSync = true;
    }
  };
}

/** Calls onChange on every change of these tables of the login's business, and when a lost connection came back. Returns the way to stop.
 *  The login is sent first, then the join. Why: a screen opened right after the login joined without it, and the cloud kept the
 *  tablet as a stranger. Example: Adam's restaurant sold a burger, and Sara's tablet at Riva read its bills again (owner, 2026-12-02).
 *  Rejoins clean up the previous channel, deduplicate pending timers, and discard stale async joins so channels never leak. */
export function watchTables(client: SupabaseClient, name: string, tables: string[], onChange: () => void, rejoinMs = 5_000, filter?: string): () => void {
  let channel: RealtimeChannel | null = null, stopped = false, waiting: ReturnType<typeof setTimeout> | undefined, gen = 0;
  const schedule = () => {
    if (stopped) return;
    clearTimeout(waiting);
    waiting = setTimeout(join, rejoinMs);
  };
  const status = onReturn(onChange, schedule);
  const join = () => {
    const mine = ++gen;
    clearTimeout(waiting);
    waiting = undefined;
    void client.realtime.setAuth().then(() => {
      if (stopped || mine !== gen) return;
      // Clear channel before removeChannel so the old channel's synchronous CLOSED event never schedules a rejoin loop.
      const prev = channel;
      channel = null;
      if (prev) void client.removeChannel(prev);
      const next = client.channel(`${name}-${Math.random().toString(36).slice(2)}`);
      for (const table of tables) {
        next.on("postgres_changes", { event: "*", schema: "public", table, ...(filter ? { filter } : {}) }, () => {
          if (!stopped && channel === next) onChange();
        });
      }
      channel = next;
      next.subscribe((st) => {
        if (!stopped && channel === next) status(st);
      });
    }, () => { if (!stopped && mine === gen) schedule(); });
  };
  join();
  return () => {
    stopped = true;
    gen++;
    clearTimeout(waiting);
    const prev = channel;
    channel = null;
    if (prev) void client.removeChannel(prev);
  };
}
