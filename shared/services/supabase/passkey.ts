// shared/services/supabase/passkey.ts — signing in with Face ID or a fingerprint (a passkey, Supabase Auth) in the customer
// app (PASSKEY SIGN-UP RULE): signing in, starting an account with no email when the phone has no passkey of ours (through
// the customer-signup cloud function; the passkey is saved at the name step's Start), adding this phone, removing one, and
// adding an email later with a code. Every failure becomes its own code (CLEAR
// ERRORS): a cancelled Face ID is never an error message, a phone that cannot make passkeys is told to use email.
// The phone talks to Supabase directly for all of it, like the email code; only the sign-up goes through the cloud.
import { isAuthRetryableFetchError, type Session, type SupabaseClient } from "@supabase/supabase-js";
import type { Passkey } from "../customer.ts";
import { DbError, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";

/** The address part of every Face ID account's login (cloud/functions/customer-signup/signup.ts, sql/rpc/fn_customer_email.sql:
 *  the same in all three, checked by signup.test.ts). No inbox receives it, so the app never shows it. */
export const STAND_IN_DOMAIN = "passkey.fasolya.com";
export const isStandIn = (email: string | null | undefined) => !!email && email.toLowerCase().endsWith(`@${STAND_IN_DOMAIN}`);


/** This browser can make and use passkeys at all (an app's built-in browser, an old phone may not). */
export function passkeySupported(): boolean {
  return typeof globalThis.PublicKeyCredential === "function" && typeof globalThis.navigator?.credentials?.create === "function";
}

/** The library's passkey error (its own isWebAuthnError is not exported): the browser's refusal, with the browser's
 *  error as its cause. */
type WebAuthnFailure = { __isWebAuthnError: true; code: string; message: string; cause?: { name?: string } };
const isWebAuthnError = (e: unknown): e is WebAuthnFailure => typeof e === "object" && e !== null && "__isWebAuthnError" in e;

/** A passkey failure as its own code. Face ID / the fingerprint closed, or no passkey of ours on this phone, look the same
 *  to the page (the phone says NotAllowedError for both): PASSKEY_CANCELLED, whose words point to the other ways in. */
export function passkeyError(e: unknown): DbError {
  if (e instanceof DbError) return e;
  if (isWebAuthnError(e)) {
    const cause = e.cause;
    if (e.code === "ERROR_CEREMONY_ABORTED" || cause?.name === "NotAllowedError" || cause?.name === "AbortError") return new DbError("PASSKEY_CANCELLED", e.message);
    if (e.code === "ERROR_AUTHENTICATOR_PREVIOUSLY_REGISTERED" || cause?.name === "InvalidStateError") return new DbError("PASSKEY_ALREADY_ADDED", e.message);
    if (e.code === "ERROR_INVALID_DOMAIN" || e.code === "ERROR_INVALID_RP_ID" || cause?.name === "SecurityError") return new DbError("PASSKEY_UNAVAILABLE", e.message);
    if (cause?.name === "NotSupportedError") return new DbError("PASSKEY_UNSUPPORTED", e.message);
    return new DbError("PASSKEY_FAILED", e.message);
  }
  const f = e as { code?: string; status?: number; name?: string; message?: string } | null;
  if (f && (f.name === "AuthRetryableFetchError" || isAuthRetryableFetchError(e))) return new DbError("OFFLINE", f.message);
  switch (f?.code) {
    case "passkey_disabled": return new DbError("PASSKEY_UNAVAILABLE", f.message);
    case "webauthn_credential_not_found": return new DbError("PASSKEY_NOT_FOUND", f.message);
    case "webauthn_credential_exists": return new DbError("PASSKEY_ALREADY_ADDED", f.message);
    case "webauthn_challenge_expired": case "webauthn_challenge_not_found": return new DbError("PASSKEY_EXPIRED", f.message);
    case "webauthn_verification_failed": return new DbError("PASSKEY_FAILED", f.message);
    case "too_many_passkeys": return new DbError("PASSKEY_LIMIT", f.message);
    case "user_banned": return new DbError("LOGIN_BLOCKED", f.message);
  }
  return toDbError(f as never);
}

/** A new account, when "Use Face ID or fingerprint" found no passkey of ours on this phone: the cloud makes the login and
 *  hands back a session (SIGNUP_LIMIT after 30 from this network in an hour). No passkey yet: the name step's Start saves it
 *  (addPasskey), from the person's own tap, which Safari asks of every Face ID request. A login left before Start (the
 *  person went back to the email) has no passkey and no account, and the cloud removes it after a day. */
export async function startPasskeySignUp(client: SupabaseClient, functionsUrl: string, publishableKey: string): Promise<Session> {
  if (!passkeySupported()) throw new DbError("PASSKEY_UNSUPPORTED");
  let res: Response;
  try {
    res = await withTimeout(fetch(`${functionsUrl}/customer-signup`, { method: "POST",
      headers: { "Content-Type": "application/json", apikey: publishableKey }, body: "{}" }));
  } catch (e) { throw e instanceof DbError ? e : new DbError("OFFLINE"); }
  const body = await res.json().catch(() => null) as { code?: string; access_token?: string; refresh_token?: string } | null;
  if (!res.ok || !body?.access_token || !body.refresh_token)
    throw new DbError(typeof body?.code === "string" ? body.code : "SIGNUP_UNAVAILABLE", `customer-signup ${res.status}`);
  const set = await withTimeout(client.auth.setSession({ access_token: body.access_token, refresh_token: body.refresh_token }));
  if (set.error || !set.data.session) throw passkeyError(set.error);
  return set.data.session;
}

/** "Use Face ID or fingerprint": the phone offers the passkeys it keeps for go.fasolya.com; no email is typed. None there, or
 *  closed, is PASSKEY_CANCELLED (the phone says the same for both): the login page then starts a new account. */
export async function signInWithPasskey(client: SupabaseClient): Promise<Session> {
  if (!passkeySupported()) throw new DbError("PASSKEY_UNSUPPORTED");
  try {
    const { data, error } = await client.auth.signInWithPasskey();
    if (error) throw error;
    if (!data.session) throw new DbError("PASSKEY_FAILED", "no session");
    return data.session;
  } catch (e) { throw passkeyError(e); }
}

export async function listPasskeys(client: SupabaseClient): Promise<Passkey[]> {
  const { data, error } = await withTimeout(client.auth.passkey.list());
  if (error) throw passkeyError(error);
  return (data ?? []).map((p) => ({ id: p.id, name: p.friendly_name ?? null, createdAt: p.created_at, lastUsedAt: p.last_used_at ?? null }));
}

/** "Add this phone": a second passkey for another phone (an iPhone and an Android, each keeps its own); also the first
 *  one of an account started with Face ID, at the name step's Start. */
export async function addPasskey(client: SupabaseClient): Promise<void> {
  if (!passkeySupported()) throw new DbError("PASSKEY_UNSUPPORTED");
  try {
    const { error } = await client.auth.registerPasskey();
    if (error) throw error;
  } catch (e) { throw passkeyError(e); }
}

/** Removes one passkey. Never the last way in: with no email and one passkey, the account could never be opened again
 *  (LAST_SIGN_IN). Supabase's own API would let it, so the app checks it here, from what the cloud lists now. */
export async function removePasskey(client: SupabaseClient, id: string, hasEmail: boolean): Promise<void> {
  const keys = await listPasskeys(client);
  if (!keys.some((k) => k.id === id)) throw new DbError("NOT_FOUND");
  if (!hasEmail && keys.length <= 1) throw new DbError("LAST_SIGN_IN");
  const { error } = await withTimeout(client.auth.passkey.delete({ passkeyId: id }));
  if (error) throw passkeyError(error);
}

/** "Add email", step 1: Supabase sends a 6-digit code to the new address (its "Change email address" template); the login's
 *  email changes only once that code is typed. */
export async function sendAddEmailCode(client: SupabaseClient, email: string): Promise<void> {
  const address = email.trim().toLowerCase();
  if (!/^\S+@\S+\.\S+$/.test(address) || isStandIn(address)) throw new DbError("INVALID_VALUE");
  const { error } = await withTimeout(client.auth.updateUser({ email: address }));
  if (!error) return;
  const msg = error.message.toLowerCase();
  if (error.code === "email_exists" || msg.includes("already been registered")) throw new DbError("EMAIL_TAKEN", error.message);
  if (error.code === "over_email_send_rate_limit" || msg.includes("email rate limit")) throw new DbError("EMAIL_LIMIT", error.message);
  if (error.status === 429 || msg.includes("security purposes")) throw new DbError("CODE_TOO_SOON", error.message);
  if (error.code === "email_address_invalid" || (msg.includes("invalid") && msg.includes("email"))) throw new DbError("INVALID_VALUE", error.message);
  throw toDbError(error);
}

/** "Add email", step 2: the code proves the inbox; Supabase changes the login's email, then the caller saves it on the
 *  customer's row (set_my_customer_email). */
export async function confirmAddEmailCode(client: SupabaseClient, email: string, code: string): Promise<void> {
  const address = email.trim().toLowerCase();
  const { data, error } = await withTimeout(client.auth.verifyOtp({ email: address, token: code.trim(), type: "email_change" }));
  if (error) {
    if (error.status === 429) throw new DbError("LOGIN_BLOCKED", error.message);
    if (/expired|invalid|token/i.test(error.message)) throw new DbError("WRONG_CODE", error.message);
    throw toDbError(error);
  }
  // Supabase's "Secure email change" asks the old address too; a Face ID account's stand-in receives nothing, so the
  // project keeps it off (cloud/email-templates/README.md). Should it be on, the email did not change: said, never hidden.
  if (data.user?.email?.toLowerCase() !== address) throw new DbError("EMAIL_NOT_CHANGED", "the login's email did not change");
}
