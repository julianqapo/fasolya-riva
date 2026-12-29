// shared/services/supabase/passkey.test.ts — every way Face ID or a fingerprint can fail has its own code (CLEAR ERRORS,
// PASSKEY SIGN-UP RULE): the phone's own refusals as the Supabase library hands them on, and Supabase's answers. The
// errors are made the way the library makes them (a WebAuthnError carries the browser's DOMException as its cause).
import { test } from "node:test";
import assert from "node:assert/strict";
import { AuthApiError } from "@supabase/supabase-js";
import { DbError } from "../errors.ts";
import { forgetAfter, newAccountAfter, passkeyError, passkeyRemembered, passkeySupported, signInError, signInFirst } from "./passkey.ts";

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

test("the phone's own refusal, thrown by its window itself (Fasolya's own passkey save), has the same codes", () => {
  assert.equal(passkeyError(new DOMException("closed", "NotAllowedError")).code, "PASSKEY_CANCELLED");
  assert.equal(passkeyError(new DOMException("x", "AbortError")).code, "PASSKEY_CANCELLED");
  assert.equal(passkeyError(new DOMException("x", "InvalidStateError")).code, "PASSKEY_ALREADY_ADDED");
  assert.equal(passkeyError(new DOMException("x", "SecurityError")).code, "PASSKEY_UNAVAILABLE");
  assert.equal(passkeyError(new DOMException("x", "NotSupportedError")).code, "PASSKEY_UNSUPPORTED");
  assert.equal(passkeyError(new DOMException("x", "UnknownError")).code, "PASSKEY_FAILED");
});

test("signing in: after the finger, a passkey the cloud no longer knows opens nothing (PASSKEY_NOT_FOUND)", () => {
  // Supabase answers a removed passkey "verification failed" (tried on the development project, 2026-12-12)
  assert.equal(signInError(supabase("webauthn_verification_failed")).code, "PASSKEY_NOT_FOUND");
  assert.equal(signInError(supabase("webauthn_credential_not_found")).code, "PASSKEY_NOT_FOUND");
  assert.equal(signInError(webauthn("ERROR_PASSTHROUGH_SEE_CAUSE_PROPERTY", "NotAllowedError")).code, "PASSKEY_CANCELLED", "closed is never 'not found'");
  assert.equal(signInError(supabase("passkey_disabled")).code, "PASSKEY_UNAVAILABLE");
});

test("one tap (owner, 2026-12-12): sign in when a passkey is known, else a new account; never one after a real failure", () => {
  assert.equal(signInFirst(true, false), true, "this browser used one: the phone shows it");
  assert.equal(signInFirst(false, true), true, "the installed app keeps its own storage: it asks the phone first");
  assert.equal(signInFirst(false, false), false, "nothing known: a new account at once, no empty window");
  assert.equal(newAccountAfter("PASSKEY_CANCELLED"), true, "the phone showed none, or it was closed: its new-account window, same tap");
  for (const c of ["PASSKEY_NOT_FOUND", "PASSKEY_UNAVAILABLE", "PASSKEY_UNSUPPORTED", "PASSKEY_EXPIRED", "PASSKEY_FAILED", "LOGIN_BLOCKED",
    "OFFLINE", "TIMEOUT", "UNKNOWN"]) assert.equal(newAccountAfter(c), false, c);
  // a passkey deleted in the phone's password manager, while this browser remembers it: never stuck on an empty window
  assert.equal(forgetAfter(true, "PASSKEY_CANCELLED"), true, "both windows closed: the next tap goes straight to a new account");
  assert.equal(forgetAfter(false, "PASSKEY_CANCELLED"), false, "nothing was remembered");
  assert.equal(forgetAfter(true, "OFFLINE"), false, "no internet is no reason to forget a passkey");
  assert.equal(passkeyRemembered(), false, "with no storage (Node), nothing is known");
});

test("no network is OFFLINE, 5xx is not misclassified as OFFLINE, a code we already gave is kept", () => {
  assert.equal(passkeyError(new TypeError("fetch failed")).code, "OFFLINE");
  assert.equal(passkeyError(Object.assign(new Error("x"), { name: "AuthRetryableFetchError" })).code, "OFFLINE");
  assert.equal(passkeyError(Object.assign(new Error("Internal"), { name: "AuthRetryableFetchError", status: 500 })).code, "UNKNOWN");
  assert.equal(passkeyError(Object.assign(new Error('{"code":"CLOUD_UNREACHABLE","message":"down"}'), { name: "AuthRetryableFetchError", status: 502 })).code,
    "CLOUD_UNREACHABLE", "non-enumerable Error.message is preserved when normalizing AuthRetryableFetchError");
  assert.equal(passkeyError(new DbError("LAST_SIGN_IN")).code, "LAST_SIGN_IN");
});

test("without a passkey API (an app's built-in browser, Node), Face ID is not offered", () => {
  assert.equal(passkeySupported(), false);
});
