// shared/services/errors.test.ts — every request gives up instead of loading forever (CLAUDE.md section 9: no endless
// loading), and a failure's code is read from it: the database's own code, else UNKNOWN for a cause nobody foresaw.
import { test } from "node:test";
import assert from "node:assert/strict";
import { DbError, errorCode, withTimeout } from "./errors.ts";

test("a request that never answers fails with TIMEOUT; a code is read from its failure", async () => {
  assert.equal(await withTimeout(new Promise(() => {}), 10).then(() => "OK", errorCode), "TIMEOUT");
  assert.equal(errorCode(new Error("bug")), "UNKNOWN");
  assert.equal(errorCode(new DbError("NO_PERMISSION")), "NO_PERMISSION");
});
