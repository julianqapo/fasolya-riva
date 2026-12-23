// cloud/functions/admin-alert-sender/index.ts — the admin alert sender (ADMIN ALERT RULE, sql/RULES.md). check_admin_alerts
// (pg_cron every 5 minutes, through pg_net) calls it when an alert of the last day waits for its email or its push. It takes
// them with admin_alert_batch, emails every alert address through Resend (English and Arabic, message.ts), pushes to every
// admin device in its own language with Web Push, and reports each alert with admin_alert_done: the email and the push apart,
// and the devices the push service says are gone. An email Resend could not take now (busy, down), or a push every device
// failed for a reason that may pass, is left waiting and sent on the next wake. A refusal that will not pass (a wrong key, a
// bad address) is logged as ADMIN_ALERT_REFUSED in system_error_log and the alert marked sent, so it is not sent every 5
// minutes for a day; the admin app's bell still has it.
// Each email carries Resend's Idempotency-Key admin-alert-<id>, so a run that dies after sending and before reporting never
// emails the same alert twice.
// Secrets (Edge Functions > Secrets, never in the repo): ADMIN_ALERT_KEY (the same as the Vault's 'admin_alert_key'),
// RESEND_API_KEY (a sending-only key of the Resend team "fasolya"), and the push sender's VAPID_PUBLIC_KEY,
// VAPID_PRIVATE_KEY, VAPID_SUBJECT. Without RESEND_API_KEY the emails wait (and the pushes still go). Deployed with JWT
// checking off: its own key guards it.
import postgres from "npm:postgres@3.4.5";
import webpush from "npm:web-push@3.6.7";
import { ANSWER_MS, inTime, outcome, sameKey } from "../push-sender/message.ts";
import { emailFor, emailOutcome, pushFor, type Alert } from "./message.ts";

const sql = postgres(Deno.env.get("SUPABASE_DB_URL")!, { max: 1, prepare: false });
webpush.setVapidDetails(Deno.env.get("VAPID_SUBJECT") ?? "https://fasolya.com", Deno.env.get("VAPID_PUBLIC_KEY")!, Deno.env.get("VAPID_PRIVATE_KEY")!);
const FROM = "Fasolya <support@fasolya.com>";   // the sender the login codes use (pending-issues.md: Resend)

async function log(id: number, message: string, details: Record<string, unknown>) {
  try {
    await sql`SELECT public.log_system_error(0, 'cron_job', 'ADMIN_ALERT_REFUSED', ${message}, ${sql.json(details)},
      'warning'::public.error_severity, 'admin_alert', ${id})`;
  } catch (e) { console.error("admin-alert-sender: could not log", e instanceof Error ? e.message : e); }
}

/** The email to every address, one email each (no address sees another): sent, later, or refused. */
async function sendEmail(a: Alert, key: string | undefined): Promise<"sent" | "later" | "refused"> {
  if (!a.email || a.emails.length === 0) return "sent";   // nothing to send: done
  if (!key) return "later";
  const m = emailFor(a, Deno.env.get("ADMIN_APP_URL") || undefined);   // set only on the development project
  try {
    const r = await fetch("https://api.resend.com/emails/batch", {
      method: "POST",
      headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json", "Idempotency-Key": `admin-alert-${a.id}` },
      body: JSON.stringify(a.emails.slice(0, 100).map((to) => ({ from: FROM, to: [to], subject: m.subject, text: m.text, html: m.html }))),
      signal: AbortSignal.timeout(10_000),
    });
    const o = emailOutcome(r.status);
    if (o === "refused") await log(a.id, `the email service refused the alert email (${r.status})`, { status: r.status, kind: a.kind });
    return o;
  } catch { return "later"; }
}

Deno.serve(async (req) => {
  if (!sameKey(req.headers.get("x-admin-alert-key"), Deno.env.get("ADMIN_ALERT_KEY"))) return new Response("no", { status: 401 });
  const resend = Deno.env.get("RESEND_API_KEY");
  const [{ b }] = await sql<{ b: Alert[] }[]>`SELECT public.admin_alert_batch(50) AS b`;
  let done = 0;
  for (const a of b) {
    try {
      const email = await sendEmail(a, resend);
      const pushes = a.push ? await Promise.all(a.devices.map(async (d) => {
        try {
          const r = await inTime(webpush.sendNotification({ endpoint: d.endpoint, keys: { p256dh: d.p256dh, auth: d.auth } },
            JSON.stringify(pushFor(a, d.language)), { TTL: 3600, urgency: "high", timeout: ANSWER_MS }));
          return { d, o: outcome(r.statusCode) };
        } catch (e) { return { d, o: outcome((e as { statusCode?: number }).statusCode ?? 503) }; }
      })) : [];
      const gone = pushes.filter((x) => x.o === "gone").map((x) => x.d.endpoint);
      // every device failed for a reason that may pass: the push waits for the next wake
      const pushLater = pushes.length > 0 && pushes.every((x) => x.o === "later");
      if (pushes.some((x) => x.o === "refused")) await log(a.id, "the push service refused an admin device", { kind: a.kind });
      await sql`SELECT public.admin_alert_done(${a.id}, ${email !== "later"}, ${!pushLater}, ${gone})`;
      done++;
    } catch (e) {
      // one alert that fails unforeseen waits for the next wake; the others still go
      console.error("admin-alert-sender: alert", a.id, e instanceof Error ? e.message : e);
    }
  }
  return new Response(JSON.stringify({ done }), { headers: { "Content-Type": "application/json" } });
});
