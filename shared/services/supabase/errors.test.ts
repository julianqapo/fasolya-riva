// shared/services/supabase/errors.test.ts — the database's error codes reach the page as codes, never as raw text.
import { test } from "node:test";
import assert from "node:assert/strict";
import { toDbError } from "./errors.ts";
import { DbError, onNoAnswer, withTimeout } from "../errors.ts";

test("fn_raise's code and optional row detail are read from the error's detail", () => {
  const plain = toDbError({ message: "x", details: '{"code":"PRICE_CHANGED","table":null,"id":null}' });
  assert.deepEqual([plain.code, plain.table, plain.recordId], ["PRICE_CHANGED", undefined, undefined]);
  const withRow = toDbError({ message: "x", details: '{"code":"CUSTOMER_NAME_TAKEN","table":"debt_request","id":42}' });
  assert.deepEqual([withRow.code, withRow.table, withRow.recordId], ["CUSTOMER_NAME_TAKEN", "debt_request", 42]);
});
test("a code of ours with no detail is kept; a database's or a library's own code is not one of ours", () => {
  assert.equal(toDbError({ code: "CLOUD_UNREACHABLE", message: "the cloud cannot be reached from the shop PC" }).code, "CLOUD_UNREACHABLE", "before: Something went wrong");
  assert.equal(toDbError({ code: "EMERGENCY_CLOSED", message: "x" }).code, "EMERGENCY_CLOSED");
  for (const code of ["P0001", "42501", "PGRST204", "otp_disabled"]) assert.equal(toDbError({ code, message: "x" }).code, "UNKNOWN", code);
  assert.equal(toDbError({ code: "PGRST116", message: "0 rows" }).code, "NOT_FOUND");
  for (const e of [
    { code: "PGRST301", message: "JWT expired" }, { code: "PGRST302", message: "no auth" }, { code: "PGRST303", message: "JWT expired" },
    { name: "AuthSessionMissingError", message: "missing" },
    { code: "session_not_found", message: "x" }, { code: "session_expired", message: "x" }, { code: "bad_jwt", message: "x" },
    { code: "no_authorization", message: "x" }, { code: "refresh_token_not_found", message: "x" }, { code: "refresh_token_already_used", message: "x" },
    { name: "StorageApiError", statusCode: "401", message: "jwt expired" },
  ]) assert.equal(toDbError(e).code, "LOGIN_AGAIN", JSON.stringify(e));
  assert.equal(toDbError({ code: "", message: "DbError: CLOUD_UNREACHABLE: down" }).code, "CLOUD_UNREACHABLE", "postgrest-js wrapped accessToken DbError");
  assert.equal(toDbError({ code: "", message: "DbError: TIMEOUT" }).code, "TIMEOUT");
  assert.equal(toDbError({ code: "", message: "DbError: OFFLINE: no network" }).code, "OFFLINE");
  assert.equal(toDbError({ code: "", message: 'DbError: {"code":"CLOUD_UNREACHABLE"}' }).code, "CLOUD_UNREACHABLE");
  assert.equal(toDbError({ name: "AuthRetryableFetchError", message: "{}" }).code, "OFFLINE", "the email login while the server cannot be reached");
  assert.equal(toDbError({ name: "AuthRetryableFetchError", status: 0, message: "{}" }).code, "OFFLINE");
  assert.equal(toDbError({ name: "AuthRetryableFetchError", status: 502, message: '{"code":"CLOUD_UNREACHABLE","message":"down"}' }).code, "CLOUD_UNREACHABLE");
  assert.equal(toDbError({ name: "AuthRetryableFetchError", status: 500, message: "Internal Server Error" }).code, "UNKNOWN");
  assert.equal(toDbError({ name: "AuthRetryableFetchError", status: 504, message: "Gateway Timeout" }).code, "TIMEOUT");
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
