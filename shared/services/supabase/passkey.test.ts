// shared/services/supabase/passkey.test.ts — every way Face ID or a fingerprint can fail has its own code (CLEAR ERRORS,
// PASSKEY SIGN-UP RULE): the phone's own refusals as the Supabase library hands them on, and Supabase's answers. The
// errors are made the way the library makes them (a WebAuthnError carries the browser's DOMException as its cause).
import { test } from "node:test";
import assert from "node:assert/strict";
import { AuthApiError } from "@supabase/supabase-js";
import { DbError } from "../errors.ts";
import { passkeyError, passkeySupported } from "./passkey.ts";

/** The library's WebAuthnError: its marker, its code, and the browser's error as its cause. */
const webauthn = (code: string, cause?: string) =>
  Object.assign(new Error("passkey"), { __isWebAuthnError: true, code, cause: cause ? new DOMException("x", cause) : undefined });
const supabase = (code: string, status = 400) => new AuthApiError("refused", status, code);

test("the phone's refusals: closed or none here, already added, wrong address, no support, anything else", () => {
  assert.equal(passkeyError(webauthn("ERROR_CEREMONY_ABORTED")).code, "PASSKEY_CANCELLED");
  assert.equal(passkeyError(webauthn("ERROR_PASSTHROUGH_SEE_CAUSE_PROPERTY", "NotAllowedError")).code, "PASSKEY_CANCELLED",
    "Face ID closed, or no passkey of ours on this phone (the phone says the same for both)");
  assert.equal(passkeyError(webauthn("ERROR_PASSTHROUGH_SEE_CAUSE_PROPERTY", "AbortError")).code, "PASSKEY_CANCELLED");
  assert.equal(passkeyError(webauthn("ERROR_AUTHENTICATOR_PREVIOUSLY_REGISTERED", "InvalidStateError")).code, "PASSKEY_ALREADY_ADDED");
  assert.equal(passkeyError(webauthn("ERROR_INVALID_RP_ID", "SecurityError")).code, "PASSKEY_UNAVAILABLE");
  assert.equal(passkeyError(webauthn("ERROR_PASSTHROUGH_SEE_CAUSE_PROPERTY", "NotSupportedError")).code, "PASSKEY_UNSUPPORTED");
  assert.equal(passkeyError(webauthn("ERROR_PASSTHROUGH_SEE_CAUSE_PROPERTY", "UnknownError")).code, "PASSKEY_FAILED");
});

test("Supabase's answers, each its own code", () => {
  const cases: Record<string, string> = { passkey_disabled: "PASSKEY_UNAVAILABLE", webauthn_credential_not_found: "PASSKEY_NOT_FOUND",
    webauthn_credential_exists: "PASSKEY_ALREADY_ADDED", webauthn_challenge_expired: "PASSKEY_EXPIRED",
    webauthn_challenge_not_found: "PASSKEY_EXPIRED", webauthn_verification_failed: "PASSKEY_FAILED", too_many_passkeys: "PASSKEY_LIMIT",
    user_banned: "LOGIN_BLOCKED" };
  for (const [theirs, ours] of Object.entries(cases)) assert.equal(passkeyError(supabase(theirs)).code, ours, theirs);
});

test("no network is OFFLINE, a code we already gave is kept", () => {
  assert.equal(passkeyError(new TypeError("fetch failed")).code, "OFFLINE");
  assert.equal(passkeyError(Object.assign(new Error("x"), { name: "AuthRetryableFetchError" })).code, "OFFLINE");
  assert.equal(passkeyError(new DbError("LAST_SIGN_IN")).code, "LAST_SIGN_IN");
});

test("without a passkey API (an app's built-in browser, Node), Face ID is not offered", () => {
  assert.equal(passkeySupported(), false);
});
