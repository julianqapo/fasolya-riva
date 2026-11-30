// shared/services/password.int.test.ts — the password checklist the screens show (passwordChecks in staff.ts) says yes
// exactly when the database does (fn_check_password, STAFF PASSWORD RULE), on passwords in every script the app
// supports and on the edges of each part. Why: a checklist that ticks every line while the database still refuses would
// send the owner hunting for a rule the screen never named. Runs against this computer's development database only, when
// FASOLYA_DEV_ADMIN_URL is set (scripts/dev-setup.sh), and is skipped otherwise.
import { test } from "node:test";
import assert from "node:assert/strict";
import pg from "pg";
import { passwordProblem } from "./staff.ts";

const URL = process.env.FASOLYA_DEV_ADMIN_URL;
const SAMPLES = ["1234", "riva", "Riva#2026", "ريڤا#2026", "ܪܝܒܐ!123", "ريڤا٢٠٢٦؟", "Sara 2026", "########1a", "abcdefg1", "ABCDEFG#",
  "1234567#", "abcd123،", "abcd۱۲۳!", "ab12345٫", "ab12345۔", "émile#20", "日本語パス1!", "\tab12345#", "😀😀😀😀1234#", "Ab#1234",
  "ا".repeat(35) + "1#", "ا".repeat(36) + "1#", "a1#" + "x".repeat(69), "a1#" + "x".repeat(70)];

test("the screen's password checklist agrees with the database on every sample", { skip: !URL && "set FASOLYA_DEV_ADMIN_URL" }, async () => {
  const c = new pg.Client({ connectionString: URL });
  await c.connect();
  try {
    for (const p of SAMPLES) {
      let db: string | null = null;
      try { await c.query("SELECT public.fn_check_password($1)", [p]); } catch (e) { db = String((e as { detail?: string }).detail ?? (e as Error).message).includes("WEAK_PASSWORD") ? "WEAK_PASSWORD" : (e as Error).message; }
      assert.equal(passwordProblem(p), db, JSON.stringify(p));
    }
  } finally {
    await c.end();
  }
});
