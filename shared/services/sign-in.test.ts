// shared/services/sign-in.test.ts — "could not be checked" is never "signed out": a person who opens the app with no signal is
// not asked to log in again; a login the server really refuses is.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { checkSignIn } from "./sign-in.ts";
import { DbError } from "./errors.ts";

const refused = (code: string) => checkSignIn(() => Promise.reject(new DbError(code)));

test("no internet, no answer or a broken server: not known, with its message; a refused login: signed out", async () => {
  for (const code of ["OFFLINE", "TIMEOUT", "UNKNOWN", "DATABASE_AWAY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"])
    assert.deepEqual(await refused(code), { session: null, failed: `error.${code}` });
  assert.deepEqual(await checkSignIn(() => Promise.reject(new TypeError("boom"))), { session: null, failed: "error.UNKNOWN" });
  for (const code of ["NO_PERMISSION", "LOGIN_AGAIN", "STAFF_INACTIVE", "BUSINESS_CLOSED", "CUSTOMER_INACTIVE"])
    assert.deepEqual(await refused(code), { session: null, failed: null }, code);
  const sara = { email: "sara@test.io", profile: null };
  assert.deepEqual(await checkSignIn(() => Promise.resolve(sara)), { session: sara, failed: null });
  assert.deepEqual(await checkSignIn(() => Promise.resolve(null)), { session: null, failed: null });
});

// the library answers "no session" for a login it could not renew, so a request sent with that answer goes out with no login at
// all and its refusal signs the person out; and its plain signOut() ends the login on every device
test("guard: the email login is read and ended only through device-login.ts", () => {
  const dir = "shared/services/supabase";
  for (const f of readdirSync(dir).filter((f) => f.endsWith(".ts") && !f.endsWith(".test.ts") && f !== "device-login.ts")) {
    const src = readFileSync(`${dir}/${f}`, "utf8");
    assert.ok(!src.includes("getSession("), `${f}: use deviceLogin`);
    // deleting the account ends it on every device on purpose
    assert.equal(src.match(/[cC]lient\.auth\.signOut\(/g)?.length ?? 0, f === "customer.ts" ? 1 : 0, `${f}: use leaveDevice`);
  }
});
