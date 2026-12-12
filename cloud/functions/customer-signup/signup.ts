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

/** The database's code from a refusal (fn_raise writes it as JSON in the error's detail: ERROR LAYERS RULE), else null. */
export function dbCode(e: unknown): string | null {
  const detail = (e as { detail?: unknown } | null)?.detail;
  if (typeof detail !== "string") return null;
  try {
    const d = JSON.parse(detail) as { code?: unknown };
    return typeof d.code === "string" ? d.code : null;
  } catch { return null; }
}

/** How long a Face ID account may wait for its passkey before it is removed: one that never got one (Face ID cancelled,
 *  the phone switched off on the way) can never be signed in to, and each one is billed as an active user. */
export const ORPHAN_AFTER_HOURS = 24;
