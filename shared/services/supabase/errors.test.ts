// shared/services/supabase/errors.test.ts — the database's error codes reach the page as codes, never as raw text.
import { test } from "node:test";
import assert from "node:assert/strict";
import { toDbError } from "./errors.ts";
import { DbError, onNoAnswer, withTimeout } from "../errors.ts";

test("fn_raise's code is read from the error's detail", () => {
  assert.equal(toDbError({ message: "x", details: '{"code":"PRICE_CHANGED","table":null,"id":null}' }).code, "PRICE_CHANGED");
});
test("a code of ours with no detail is kept; a database's or a library's own code is not one of ours", () => {
  assert.equal(toDbError({ code: "CLOUD_UNREACHABLE", message: "the cloud cannot be reached from the shop PC" }).code, "CLOUD_UNREACHABLE", "before: Something went wrong");
  assert.equal(toDbError({ code: "EMERGENCY_CLOSED", message: "x" }).code, "EMERGENCY_CLOSED");
  for (const code of ["P0001", "42501", "PGRST116", "otp_disabled"]) assert.equal(toDbError({ code, message: "x" }).code, "UNKNOWN", code);
  assert.equal(toDbError({ name: "AuthRetryableFetchError", message: "{}" }).code, "OFFLINE", "the email login while the server cannot be reached");
});
test("a call the database stopped for running too long is TIMEOUT, never Something went wrong", () => {
  assert.equal(toDbError({ code: "57014", message: "canceling statement due to statement timeout" }).code, "TIMEOUT", "before: UNKNOWN");
});
test("a request that never reached the server is OFFLINE; anything else UNKNOWN", () => {
  assert.equal(toDbError({ message: "TypeError: Failed to fetch" }).code, "OFFLINE");
  assert.equal(toDbError({ message: "boom", details: "not json" }).code, "UNKNOWN");
  assert.equal(toDbError(null).code, "UNKNOWN");
});

test("a request with no answer is told to onNoAnswer's listeners (OFFLINE and TIMEOUT); an answer that refused is not", async () => {
  let heard = 0;
  const stop = onNoAnswer(() => { heard++; });
  toDbError({ message: "TypeError: Failed to fetch" });
  assert.equal(heard, 1, "OFFLINE");
  toDbError({ message: "x", details: '{"code":"PRICE_CHANGED"}' });
  toDbError({ code: "DATABASE_AWAY", message: "x" });
  assert.equal(heard, 1, "the PC answered: no miss");
  await assert.rejects(withTimeout(new Promise(() => {}), 5), (e: unknown) => e instanceof DbError && e.code === "TIMEOUT");
  assert.equal(heard, 2, "TIMEOUT");
  stop();
  toDbError({ message: "network error" });
  assert.equal(heard, 2, "stopped listening");
});

test("only the database's own refusal proves that nothing was saved (FREEZE RULE)", () => {
  const detail = (code: string) => JSON.stringify({ code, table: null, id: null });
  assert.equal(toDbError({ code: "23514", message: "x", details: detail("INSUFFICIENT_STOCK") }).refused, true, "fn_raise");
  // the shop PC's own answers carry their code in the same detail (shop-pc/server/src/tablets/server.ts: appError)
  for (const code of ["DATABASE_BUSY", "DATABASE_AWAY", "CLOUD_UNREACHABLE", "UNKNOWN"])
    assert.equal(toDbError({ code, message: "x", details: detail(code) }).refused, false, code);
  assert.equal(toDbError({ code: "57014", message: "canceling statement due to statement timeout" }).refused, false);
  assert.equal(toDbError({ code: "23514", message: "violates check constraint", details: "Failing row contains (1)" }).refused, false, "a failure nobody foresaw");
  assert.equal(toDbError({ message: "TypeError: Failed to fetch" }).refused, false);
});
