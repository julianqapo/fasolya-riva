// shop-pc/server/src/printing/zone.ts — the business's own time zone, as the owner chose it at sign-up: the time on the kitchen tickets
// (print.ts) uses it, never this computer's own setting. Example: a mini-PC that came set to US time printed 09:05 on a grill
// sent at 20:05.
// Read from this PC's copy of the business, else from the cloud (a PC that only prints for a cloud business has no copy).
// Kept once known: a business's time zone never changes (register_business alone writes it), and a PC given to another business
// starts its program again (lifecycle.ts: onOtherBusiness).
import { openClient } from "../database/db.ts";
import type { Cloud } from "../cloud/cloud.ts";

/** The answer is null only while nobody can say it (not paired yet, the cloud out of reach): the caller then uses the
 *  computer's own, so a ticket never waits for it, and the next call asks again. */
export function createBusinessZone(opts: { adminUrl: string; cloud: Pick<Cloud, "read"> | null }): () => Promise<string | null> {
  let known: string | null = null;
  return async () => {
    if (known) return known;
    const zone = await fromHere(opts.adminUrl).catch(() => null) ?? await fromCloud(opts.cloud).catch(() => null);
    if (zone && isZone(zone)) known = zone;
    return known;
  };
}

async function fromHere(adminUrl: string): Promise<string | null> {
  if (!adminUrl) return null;
  const c = openClient(adminUrl);
  await c.connect();
  try { return (await c.query("SELECT timezone FROM public.business ORDER BY id LIMIT 1")).rows[0]?.timezone ?? null; }
  finally { await c.end(); }
}

/** The cloud shows this PC's login its own business only (business_server_read). */
async function fromCloud(cloud: Pick<Cloud, "read"> | null): Promise<string | null> {
  if (!cloud) return null;
  const rows = JSON.parse((await cloud.read("business", new URLSearchParams({ select: "timezone" }))).body) as { timezone: string }[];
  return rows[0]?.timezone ?? null;
}

/** PostgreSQL knows a few names this program does not ("posix/…"): formatting with one would fail every ticket. */
function isZone(name: string): boolean {
  try { new Intl.DateTimeFormat("en-GB", { timeZone: name }); return true; } catch { return false; }
}
