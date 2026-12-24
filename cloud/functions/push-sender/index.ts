// cloud/functions/push-sender/index.ts — the cloud's push sender (PUSH RULE, CLAUDE.md section 8). wake_push_sender calls
// it (pg_cron every 10 seconds, through pg_net) when a notification waits in push_outbox. It takes batches with
// push_batch, sends each device its notification in its own language with Web Push (the VAPID key pair), and marks each
// row sent with push_done, telling it which devices the push service said are gone. A row with a device that failed for a
// reason that may pass (the push service busy, or no answer in 10 seconds) is left claimed and is taken again 2 minutes
// later; the devices that need no second try are noted on it with push_later, so only the others are sent again (0402).
// A device that gave no answer gets one more try only, since it may have the notification already (0404).
// Every address is a real push service's: the tables hold only those, at most 10 a person (PUSH RULE point 9).
// Secrets (Edge Functions > Secrets, never in the repo): PUSH_SENDER_KEY (the same as the Vault's 'push_sender_key'),
// VAPID_PUBLIC_KEY, VAPID_PRIVATE_KEY, VAPID_SUBJECT. Deployed with JWT checking off: its own key guards it.
import postgres from "npm:postgres@3.4.5";
import webpush from "npm:web-push@3.6.7";
import { ANSWER_MS, BATCH, inTime, outcome, payloadFor, sameKey, settle, statusOf, type Audience, type Data, type Event, type Language } from "./message.ts";

type Device = { endpoint: string; p256dh: string; auth: string; language: Language };
type Row = { id_business: number; id: number; event: Event; audience: Audience; data: Data; devices: Device[];
  again?: boolean };   // tried before (0404)

const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 1, prepare: false });
webpush.setVapidDetails(Deno.env.get("VAPID_SUBJECT") ?? "https://fasolya.com", Deno.env.get("VAPID_PUBLIC_KEY")!, Deno.env.get("VAPID_PRIVATE_KEY")!);

Deno.serve(async (req) => {
  if (!sameKey(req.headers.get("x-push-key"), Deno.env.get("PUSH_SENDER_KEY"))) return new Response("no", { status: 401 });
  const until = Date.now() + 20_000;   // no new batch after 20 seconds; the next wake takes the rest
  let sent = 0;
  while (Date.now() < until) {
    const [{ b }] = await sql<{ b: Row[] }[]>`SELECT public.push_batch(${BATCH}) AS b`;
    if (!b.length) break;
    for (const row of b) {
      const results = await Promise.all(row.devices.map(async (d) => {
        try {
          const r = await inTime(webpush.sendNotification({ endpoint: d.endpoint, keys: { p256dh: d.p256dh, auth: d.auth } }, payloadFor(row, d.language),
            { TTL: 3600, urgency: "high", timeout: ANSWER_MS }));
          return { d, status: r.statusCode, o: outcome(r.statusCode) };
        } catch (e) {
          const status = statusOf(e);
          return { d, status, o: outcome(status) };
        }
      }));
      const { later, handled, gone } = settle(results.map((x) => ({ endpoint: x.d.endpoint, o: x.o })), !!row.again);
      // refused (a wrong key, a bad request): trying again will not help, so the device is not tried again, but the
      // developer is told (never the device address: it identifies the phone)
      // no answer on a row tried before: given up, since the phone may have it, and the developer is told the same way
      for (const [code, o, what] of [["PUSH_REFUSED", "refused", "refused"], ["PUSH_NO_ANSWER", "no_answer", "gave no answer, and is not asked again, for"]] as const) {
        const failed = results.filter((x) => x.o === o);
        if (!failed.length || (o === "no_answer" && !row.again)) continue;
        try {
          await sql`SELECT public.log_system_error(${row.id_business}, 'cron_job', ${code},
            ${`the push service ${what} ${failed.length} of ${results.length} devices`},
            ${sql.json({ event: row.event, audience: row.audience, statuses: failed.map((x) => x.status ?? null) })},
            'warning'::public.error_severity, 'push_outbox', ${row.id})`;
        } catch (e) { console.error("push-sender: could not log", e instanceof Error ? e.message : e); }
      }
      // a device failed for a reason that may pass: the row stays claimed and the next run after 2 minutes tries again,
      // only the devices that still wait (those that need no second try are noted on the row; none: nothing to note)
      // A row that cannot be settled never stops the others (NOTHING STOPS THE PROGRAM): it stays claimed and comes again.
      // At most 500 gone devices are forgotten in one call (the functions' limit); the rest go with their next notification.
      const forget = gone.slice(0, 500);
      try {
        if (later) { if (handled.length) await sql`SELECT public.push_later(${row.id_business}, ${row.id}, ${handled}, ${forget})`; }
        else await sql`SELECT public.push_done(${row.id_business}, ${row.id}, ${forget})`;
      } catch (e) { console.error("push-sender: could not settle", row.id_business, row.id, e instanceof Error ? e.message : e); }
      sent += results.filter((x) => x.o === "sent").length;
    }
  }
  return new Response(JSON.stringify({ sent }), { headers: { "Content-Type": "application/json" } });
});
