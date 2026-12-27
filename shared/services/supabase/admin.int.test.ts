// shared/services/supabase/admin.int.test.ts — the admin app's service (supabase/admin.ts) on real rows (NO DUMMY DATA RULE),
// on the development copy of the cloud database (dev-cloud.int.ts, which keeps the email code for the test to type):
// "Confirm it's you" after a lost answer (owner, 2026-12-20). The database side of every admin function is tested in
// sql_test/attack/117..125.
import { test } from "node:test";
import assert from "node:assert/strict";
import { startDevCloud, cloudSkip as skip } from "./dev-cloud.int.ts";
import { supabaseAdmin } from "./admin.ts";
import { errorCode } from "../errors.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);

test("Confirm it's you: Confirm again after no answer checks the code again, never the login this device already holds", { skip }, async () => {
  const cloud = await startDevCloud(), realFetch = globalThis.fetch, email = "support@fasolya.com";
  try {
    const { auth } = supabaseAdmin(cloud.url, cloud.publishableKey);
    await auth.sendCode(email, "en");
    assert.equal((await auth.verifyCode(email, cloud.codeFor(email)!)).email, email, "the admin is signed in");
    await auth.sendFreshCode("en");
    const fresh = cloud.codeFor(email)!;
    let checks = 0;
    // the cloud takes the code, and its answer never comes back
    globalThis.fetch = async (u, o) => {
      if (!String(u).includes("/auth/v1/verify")) return realFetch(u, o);
      checks++;
      await realFetch(u, o);
      throw new TypeError("fetch failed");
    };
    assert.notEqual(await code(auth.verifyFreshCode(fresh)), "OK", "no answer: the window stays open");
    globalThis.fetch = async (u, o) => { if (String(u).includes("/auth/v1/verify")) checks++; return realFetch(u, o); };
    assert.equal(await code(auth.verifyFreshCode(fresh)), "WRONG_CODE", "Confirm again: the code is checked, and the lost try used it");
    assert.equal(checks, 2, "both taps asked the cloud; the login held from before was never taken as proof");
    await auth.sendFreshCode("en");
    assert.equal(await code(auth.verifyFreshCode(cloud.codeFor(email)!)), "OK", "Send the code again: the new code confirms");
  } finally { globalThis.fetch = realFetch; await cloud.close(); }
});
