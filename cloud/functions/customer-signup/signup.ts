// cloud/functions/customer-signup/signup.ts — the parts of the Face ID sign-up that need no server (PASSKEY SIGN-UP RULE):
// the stand-in address a Face ID account carries, and the database's own code from a refusal. Plain TypeScript, so the
// same code runs in the Edge Function and in the tests.

/** The address part of every Face ID account's login. Fasolya owns fasolya.com and gives this name no mail server, so no
 *  inbox ever receives a code sent there. Written the same in sql/rpc/fn_customer_email.sql and
 *  shared/services/supabase/passkey.ts (signup.test.ts checks all three). */
export const STAND_IN_DOMAIN = "passkey.fasolya.com";

/** A new account's stand-in address: a random id, so nobody can guess another account's. */
export function standInEmail(id: string): string {
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(id)) throw new Error("not a random id");
  return `${id}@${STAND_IN_DOMAIN}`;
}

/** What the phone asks (PASSKEY SIGN-UP RULE): an empty body or {} makes a new Face ID login; {"cancel": true} removes the
 *  caller's own one again when Face ID was not saved (nothing is kept without the finger: owner, 2026-12-12). Anything else,
 *  or a body over 1 KB, is null: refused with INVALID_VALUE, never guessed. */
export function askOf(body: string): "signup" | "cancel" | null {
  if (body.length > 1024) return null;
  if (body.trim() === "") return "signup";
  let v: unknown;
  try { v = JSON.parse(body); } catch { return null; }
  if (typeof v !== "object" || v === null || Array.isArray(v)) return null;
  const keys = Object.keys(v);
  if (keys.length === 0) return "signup";
  return keys.length === 1 && (v as { cancel?: unknown }).cancel === true ? "cancel" : null;
}

/** The access token from an Authorization header ("Bearer <token>"), else null. */
export function bearer(header: string | null): string | null {
  const m = /^Bearer\s+(\S+)$/i.exec(header?.trim() ?? "");
  return m ? m[1] : null;
}

/** The database's code from a refusal (fn_raise writes it as JSON in the error's detail: ERROR LAYERS RULE), else null. */
export function dbCode(e: unknown): string | null {
  const detail = (e as { detail?: unknown } | null)?.detail;
  if (typeof detail !== "string") return null;
  try {
    const d = JSON.parse(detail) as { code?: unknown };
    return typeof d.code === "string" ? d.code : null;
  } catch { return null; }
}

/** How long a Face ID login may wait for its passkey before it is removed, when the phone's cancel never came (the phone
 *  switched off on the way): it can never be signed in to, and each one is billed as an active user. */
export const ORPHAN_AFTER_HOURS = 24;
