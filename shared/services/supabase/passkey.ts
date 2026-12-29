// shared/services/supabase/passkey.ts — signing in with Face ID or a fingerprint (a passkey, Supabase Auth) in the customer
// app (PASSKEY SIGN-UP RULE): signing in, starting an account with no email when this browser knows no passkey of ours
// (through the customer-signup cloud function, which also removes that login again when the finger was not placed), saving
// the passkey, adding this phone, removing one, and adding an email later with a code. Every failure becomes its own code
// (CLEAR ERRORS): a cancelled Face ID says how to try again, a phone that cannot make passkeys is told to use email.
// The phone talks to Supabase directly for all of it, like the email code; only the sign-up goes through the cloud.
import { isAuthRetryableFetchError, type Session, type SupabaseClient } from "@supabase/supabase-js";
import type { Passkey } from "../customer.ts";
import { DbError, heardNoAnswer, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";
import { deviceLogin, leaveDevice } from "./device-login.ts";

/** The address part of every Face ID account's login (cloud/functions/customer-signup/signup.ts, sql/rpc/fn_customer_email.sql:
 *  the same in all three, checked by signup.test.ts). No inbox receives it, so the app never shows it. */
export const STAND_IN_DOMAIN = "passkey.fasolya.com";
export const isStandIn = (email: string | null | undefined) => !!email && email.toLowerCase().endsWith(`@${STAND_IN_DOMAIN}`);


/** This browser made or used a Fasolya passkey: "Use Face ID or fingerprint" then signs in; without it, it makes a new account
 *  at once (owner, 2026-12-12: one tap, the finger, in). Why a memory: a phone never says whether it keeps a passkey for a
 *  site without showing its window, and that window with nothing in it ("Scan QR code") confused people. Kept on Log out
 *  (the passkey is still on the phone), dropped when the account is deleted or its passkey no longer opens anything. */
const MEMORY = "fasolya:passkey";
export const passkeyRemembered = () => { try { return localStorage.getItem(MEMORY) === "1"; } catch { return false; } };
export const rememberPasskey = () => { try { localStorage.setItem(MEMORY, "1"); } catch { /* private mode: asks the phone next time */ } };
export const forgetPasskey = () => { try { localStorage.removeItem(MEMORY); } catch { /* nothing kept */ } };

/** Opened as the app installed on the home screen. An iPhone's installed app keeps its own storage, apart from Safari's, so it
 *  does not know the account made in Safari: it asks the phone first. */
export const installedApp = () => typeof window !== "undefined" &&
  (window.matchMedia?.("(display-mode: standalone)").matches === true || (navigator as { standalone?: boolean }).standalone === true);

/** "Use Face ID or fingerprint" signs in first when this browser knows a passkey of ours, or in the installed app, which
 *  cannot know; otherwise it makes a new account at once, with no window that shows nothing. */
export const signInFirst = (known: boolean, installed: boolean) => known || installed;
/** After a sign-in whose window was closed (the phone showed none, or the person closed it), the same tap goes on to a new
 *  account: its own window asks the finger, and closing that one keeps nothing. Never after a real failure (no internet,
 *  Face ID off on the project). Why also when this browser knew one (owner, 2026-12-12): a passkey deleted in the phone's
 *  password manager leaves the browser remembering it, and every tap showed an empty window and "closed", for ever. */
export const newAccountAfter = (code: string) => code === "PASSKEY_CANCELLED";
/** Both windows closed in a browser that remembered a passkey: it is forgotten, so the next tap goes straight to a new
 *  account with the person's own tap (an iPhone before iOS 17.4 refuses the second window in the same tap). The cost: a
 *  person who closed both by mistake makes a new account on that next tap instead of seeing their passkey. */
export const forgetAfter = (known: boolean, code: string) => known && code === "PASSKEY_CANCELLED";

/** This browser can make and use passkeys at all (an app's built-in browser, an old phone may not). */
export function passkeySupported(): boolean {
  return typeof globalThis.PublicKeyCredential === "function" && typeof globalThis.navigator?.credentials?.create === "function";
}

/** The library's passkey error (its own isWebAuthnError is not exported): the browser's refusal, with the browser's
 *  error as its cause. */
type WebAuthnFailure = { __isWebAuthnError: true; code: string; message: string; cause?: { name?: string } };
const isWebAuthnError = (e: unknown): e is WebAuthnFailure => typeof e === "object" && e !== null && "__isWebAuthnError" in e;

/** The phone's own refusal (a DOMException's name) as a code, else null. NotAllowedError is both "closed" and "none of
 *  ours on this phone" (the phone says the same for both): PASSKEY_CANCELLED, whose words say how to try again. */
function browserCode(name: string | undefined): string | null {
  switch (name) {
    case "NotAllowedError": case "AbortError": return "PASSKEY_CANCELLED";
    case "InvalidStateError": return "PASSKEY_ALREADY_ADDED";
    case "SecurityError": return "PASSKEY_UNAVAILABLE";
    case "NotSupportedError": return "PASSKEY_UNSUPPORTED";
  }
  return null;
}

/** A passkey failure as its own code: the library's, the phone's own, or the cloud's. */
export function passkeyError(e: unknown): DbError {
  if (e instanceof DbError) return e;
  if (isWebAuthnError(e)) {
    if (e.code === "ERROR_CEREMONY_ABORTED") return new DbError("PASSKEY_CANCELLED", e.message);
    if (e.code === "ERROR_AUTHENTICATOR_PREVIOUSLY_REGISTERED") return new DbError("PASSKEY_ALREADY_ADDED", e.message);
    if (e.code === "ERROR_INVALID_DOMAIN" || e.code === "ERROR_INVALID_RP_ID") return new DbError("PASSKEY_UNAVAILABLE", e.message);
    return new DbError(browserCode(e.cause?.name) ?? "PASSKEY_FAILED", e.message);
  }
  if (typeof DOMException !== "undefined" && e instanceof DOMException) return new DbError(browserCode(e.name) ?? "PASSKEY_FAILED", e.message);
  const f = e as { code?: string; status?: number; name?: string; message?: string } | null;
  if (f && (f.name === "AuthRetryableFetchError" || isAuthRetryableFetchError(e)))
    return toDbError({ name: "AuthRetryableFetchError", message: f.message, status: f.status, code: f.code });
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

/** A new account, when this browser knows no passkey of ours: the cloud makes the login and hands back a session
 *  (SIGNUP_LIMIT after 30 from this network in an hour). No passkey yet: savePasskey adds it in the same tap, and
 *  dropPasskeySignUp removes the login again when the finger was not placed. */
export async function startPasskeySignUp(client: SupabaseClient, functionsUrl: string, publishableKey: string): Promise<Session> {
  if (!passkeySupported()) throw new DbError("PASSKEY_UNSUPPORTED");
  let res: Response;
  try {
    res = await withTimeout(fetch(`${functionsUrl}/customer-signup`, { method: "POST",
      headers: { "Content-Type": "application/json", apikey: publishableKey }, body: "{}" }));
  } catch (e) { if (!(e instanceof DbError)) heardNoAnswer(); throw e instanceof DbError ? e : new DbError("OFFLINE"); }
  const body = await res.json().catch(() => null) as { code?: string; access_token?: string; refresh_token?: string } | null;
  if (!res.ok || !body?.access_token || !body.refresh_token)
    throw new DbError(typeof body?.code === "string" ? body.code : "SIGNUP_UNAVAILABLE", `customer-signup ${res.status}`);
  const set = await withTimeout(client.auth.setSession({ access_token: body.access_token, refresh_token: body.refresh_token }));
  if (set.error || !set.data.session) throw passkeyError(set.error);
  return set.data.session;
}

/** The finger was not placed: the login customer-signup just made is removed at once, then this device signs out (owner,
 *  2026-12-12: nothing is kept without the finger). The cloud removes only a stand-in with no passkey and no account, so a
 *  passkey saved after all is kept. Never fails: with no answer, the cloud removes it after a day. */
export async function dropPasskeySignUp(client: SupabaseClient, functionsUrl: string, publishableKey: string): Promise<void> {
  const token = (await deviceLogin(client).catch(() => null))?.access_token;
  if (token) await withTimeout(fetch(`${functionsUrl}/customer-signup`, { method: "POST",
    headers: { "Content-Type": "application/json", apikey: publishableKey, Authorization: `Bearer ${token}` }, body: '{"cancel":true}' })).catch(() => undefined);
  await leaveDevice(client);
}

/** Signs in with a passkey this phone keeps for go.fasolya.com; no email is typed. Closed (or none on this phone) is
 *  PASSKEY_CANCELLED. A passkey the cloud no longer knows (removed on Account, or its account deleted) is PASSKEY_NOT_FOUND:
 *  the finger was placed, and it opens nothing. */
export async function signInWithPasskey(client: SupabaseClient): Promise<Session> {
  if (!passkeySupported()) throw new DbError("PASSKEY_UNSUPPORTED");
  try {
    const { data, error } = await client.auth.signInWithPasskey();
    if (error) throw error;
    if (!data.session) throw new DbError("PASSKEY_FAILED", "no session");
    return data.session;
  } catch (e) { throw signInError(e); }
}

/** A sign-in's failure as its code. After the finger, the cloud's "verification failed" is PASSKEY_NOT_FOUND: Supabase
 *  answers a removed passkey so, not credential_not_found (tried on the development project, 2026-12-12), and to the
 *  customer both mean this passkey opens nothing. */
export const signInError = (e: unknown): DbError =>
  !isWebAuthnError(e) && (e as { code?: string } | null)?.code === "webauthn_verification_failed"
    ? new DbError("PASSKEY_NOT_FOUND", (e as Error).message) : passkeyError(e);

const fromB64 = (s: string) => Uint8Array.from(atob(s.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(s.length / 4) * 4, "=")), (c) => c.charCodeAt(0));
const toB64 = (b: ArrayBuffer) => btoa(String.fromCharCode(...new Uint8Array(b))).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
type Json = Record<string, any>;   // eslint-disable-line @typescript-eslint/no-explicit-any

/** Saves a passkey on this phone for the signed-in login, in Supabase's two steps, so the phone's window can say "Fasolya"
 *  where Supabase puts the login's address. Why: a Face ID account's address is its stand-in, and Apple's window read
 *  "Save a passkey for 0b9c2a1e-…@passkey.fasolya.com", an address the customer never saw. A real email is kept. */
async function savePasskey(client: SupabaseClient): Promise<void> {
  const { data, error } = await withTimeout(client.auth.passkey.startRegistration());
  if (error || !data) throw passkeyError(error);
  const o = data.options as unknown as Json;
  const label = isStandIn(o.user?.name) ? "Fasolya" : o.user?.name;
  const publicKey = { ...o, challenge: fromB64(o.challenge), user: { ...o.user, id: fromB64(o.user.id), name: label, displayName: label },
    excludeCredentials: (o.excludeCredentials ?? []).map((c: Json) => ({ ...c, id: fromB64(c.id) })) } as unknown as PublicKeyCredentialCreationOptions;
  let made: PublicKeyCredential | null;
  try { made = await navigator.credentials.create({ publicKey }) as PublicKeyCredential | null; } catch (e) { throw passkeyError(e); }
  if (!made) throw new DbError("PASSKEY_CANCELLED");
  const r = made.response as AuthenticatorAttestationResponse;
  const credential = typeof made.toJSON === "function" ? made.toJSON() : { id: made.id, rawId: made.id, type: "public-key",
    response: { attestationObject: toB64(r.attestationObject), clientDataJSON: toB64(r.clientDataJSON) },
    clientExtensionResults: made.getClientExtensionResults(), authenticatorAttachment: made.authenticatorAttachment ?? undefined };
  const v = await withTimeout(client.auth.passkey.verifyRegistration({ challengeId: data.challenge_id, credential: credential as never }));
  if (v.error) throw passkeyError(v.error);
}

export async function listPasskeys(client: SupabaseClient): Promise<Passkey[]> {
  const { data, error } = await withTimeout(client.auth.passkey.list());
  if (error) throw passkeyError(error);
  return (data ?? []).map((p) => ({ id: p.id, name: p.friendly_name ?? null, createdAt: p.created_at, lastUsedAt: p.last_used_at ?? null }));
}

/** "Add this phone": a second passkey for another phone (an iPhone and an Android, each keeps its own); also the first
 *  one of an account started with Face ID, in the same tap. This browser then remembers it. */
export async function addPasskey(client: SupabaseClient): Promise<void> {
  if (!passkeySupported()) throw new DbError("PASSKEY_UNSUPPORTED");
  await savePasskey(client);
  rememberPasskey();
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
  if (!/^\S+@\S+\.\S+$/.test(address) || isStandIn(address)) throw new DbError("EMAIL_INVALID");
  const { error } = await withTimeout(client.auth.updateUser({ email: address }));
  if (!error) return;
  const msg = error.message.toLowerCase();
  if (error.code === "email_exists" || msg.includes("already been registered")) throw new DbError("EMAIL_TAKEN", error.message);
  if (error.code === "over_email_send_rate_limit" || msg.includes("email rate limit")) throw new DbError("EMAIL_LIMIT", error.message);
  if (error.status === 429 || msg.includes("security purposes")) throw new DbError("CODE_TOO_SOON", error.message);
  if (error.code === "email_address_invalid" || (msg.includes("invalid") && msg.includes("email"))) throw new DbError("EMAIL_INVALID", error.message);
  throw toDbError(error);
}

/** "Add email", step 2: the code proves the inbox; Supabase changes the login's email, then the caller saves it on the
 *  customer's row (set_my_customer_email). */
export async function confirmAddEmailCode(client: SupabaseClient, email: string, code: string): Promise<void> {
  const address = email.trim().toLowerCase();
  const { data, error } = await withTimeout(client.auth.verifyOtp({ email: address, token: code.trim(), type: "email_change" }));
  if (error) {
    if (isAuthRetryableFetchError(error)) throw toDbError(error);
    if (error.status === 429) throw new DbError("LOGIN_BLOCKED", error.message);
    if (error.code === "otp_expired" || /\b(otp|token)\b.*(expired|invalid)|(expired|invalid).*\b(otp|token)\b/i.test(error.message))
      throw new DbError("WRONG_CODE", error.message);
    throw toDbError(error);
  }
  // Supabase's "Secure email change" asks the old address too; a Face ID account's stand-in receives nothing, so the
  // project keeps it off (cloud/email-templates/README.md). Should it be on, the email did not change: said, never hidden.
  if (data.user?.email?.toLowerCase() !== address) throw new DbError("EMAIL_NOT_CHANGED", "the login's email did not change");
}
