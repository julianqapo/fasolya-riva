// shared/services/supabase/device-login.ts — the email login (Supabase Auth) kept on this device, the same for owners (staff
// app) and customers (customer app): reading it, and leaving this device. Both work with a weak signal or none, where the
// library's own answers mislead: "no session" for a login it could not renew, and a log out that keeps the login.
import { isAuthRetryableFetchError, type Session, type SupabaseClient } from "@supabase/supabase-js";
import { DbError, heardNoAnswer, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";

/** The login kept on this device, or null when there is none. A login that could not be renewed because the internet is gone
 *  or the server returned 5xx is never "no login": the library answers no session then, and a person opening the app after an
 *  hour with a weak signal was taken for signed out. Only status 0/missing is OFFLINE; HTTP 5xx (incl. shop-PC 502) keeps its code. */
export async function deviceLogin(client: SupabaseClient): Promise<Session | null> {
  const { data, error } = await withTimeout(client.auth.getSession());
  if (error && isAuthRetryableFetchError(error)) {
    const status = (error as { status?: number }).status ?? 0;
    if (!status) {
      heardNoAnswer();
      throw new DbError("OFFLINE", `OFFLINE: no network to renew the login: ${error.message}`);
    }
    const err = toDbError(error);
    throw new DbError(err.code, err.code === "UNKNOWN" ? err.message : `${err.code}: ${err.message}`);
  }
  return data.session;
}

/** Ends the login on this device only, also with no internet: the library removes it here first, then tells the cloud. (Its
 *  default, every device, keeps the login here when the cloud cannot be reached, and ends it on the person's other devices.) */
export async function leaveDevice(client: SupabaseClient): Promise<void> {
  await withTimeout(client.auth.signOut({ scope: "local" })).catch(async () => {
    // it first waits up to 30 seconds to renew an old login: remove it now, so closing the app meanwhile does not keep it
    const { storage, storageKey } = client.auth as unknown as { storage: { removeItem(key: string): void | Promise<void> }; storageKey: string };
    try { await storage.removeItem(storageKey); } catch { /* nothing kept */ }
  });
}
