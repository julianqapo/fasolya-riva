// shared/services/errors.test.ts — every request gives up instead of loading forever (CLAUDE.md section 9: no endless
// loading), and a failure's code is read from it: the database's own code, else UNKNOWN for a cause nobody foresaw.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";
import { DbError, errorCode, retryHelps, withTimeout } from "./errors.ts";

test("a request that never answers fails with TIMEOUT; a code is read from its failure", async () => {
  assert.equal(await withTimeout(new Promise(() => {}), 10).then(() => "OK", errorCode), "TIMEOUT");
  assert.equal(errorCode(new Error("bug")), "UNKNOWN");
  assert.equal(errorCode(new DbError("NO_PERMISSION")), "NO_PERMISSION");
});

// "Try again" only where it can help (owner, 2026-12-06): permanent refusals answer the same every time.
test("retryHelps: no Try again for permanent refusals, Try again for the rest", () => {
  for (const k of [
    "error.NO_PERMISSION", "error.STAFF_INACTIVE", "NO_PERMISSION", "error.CUSTOMER_INACTIVE",
    "error.BUSINESS_CLOSED", "error.SUBSCRIPTION_EXPIRED", "error.SERVER_REPLACED", "error.CLOUD_ONLY",
    "error.EMERGENCY_CLOSED", "error.EMAIL_LOGIN_NEEDED", "error.BILL_MISSING", "error.SUPPLIER_MISSING",
    "error.LOGIN_AGAIN", "error.OTHER_PAGE",
  ]) assert.equal(retryHelps(k), false, k);
  for (const k of ["error.TIMEOUT", "error.OFFLINE", "error.UNKNOWN", "error.DATABASE_AWAY", null, undefined])
    assert.equal(retryHelps(k), true, String(k));
});
test("every staff page's Try again after a failed load asks retryHelps first", () => {
  const bad: string[] = [];
  for (const f of globSync("apps/staff/app/**/*.sections.tsx").concat(globSync("apps/staff/app/**/online-orders.approved.tsx")))
    readFileSync(f, "utf8").split("\n").forEach((l, i) => {
      if (l.includes('data-help="retry"') && !l.includes("retryHelps(") && !l.includes("ph.retry")) bad.push(`${f}:${i + 1}`);
    });
  assert.deepEqual(bad, [], "a Try again beside a refusal that cannot change; wrap it in retryHelps(<the error shown>)");
});
