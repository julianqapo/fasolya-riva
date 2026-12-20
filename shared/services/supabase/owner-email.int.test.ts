// shared/services/supabase/owner-email.int.test.ts — Settings → General shows the owner the email they log in with (owner,
// 2026-12-20): the Settings service reads it from the business's own row, on real rows (NO DUMMY DATA RULE) on the development
// cloud database (dev-cloud.int.ts). The shop PC side, with the owner's POS login, is in settings.int.test.ts. Reads only.
// Skipped without the development cloud database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevCloud, cloudSkip as skip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseSettings } from "./settings.ts";

let dev: DevCloud;
before(async () => { if (!skip) dev = await startDevCloud(); });
after(async () => { if (!skip) await dev.close(); });

test("the owner reads their own business's login email, never another business's", { skip }, async () => {
  const email = async (id: number) => (await dev.admin.query("SELECT email FROM public.business WHERE id = $1", [id])).rows[0].email as string;
  const riva = supabaseSettings(await dev.owner(1), () => {});
  const adam = supabaseSettings(await dev.owner(2), () => {});
  assert.equal((await riva.business()).ownerEmail, await email(1));
  assert.equal((await adam.business()).ownerEmail, await email(2));
  assert.notEqual(await email(1), await email(2));
});
