// shared/services/device-name.ts — this browser's own random name, made once and kept on the device. The staff login sends
// it (supabase/auth.ts, signInStaff), and a shop PC knows the tablet by it at any address (LOGIN TRY LIMIT RULE point 7,
// sql/rpc/check_staff_password.sql). Why: the shop PC knew a tablet by its address alone, and the router changes addresses.
// Example: someone on the Wi-Fi guesses "omar"; after a power cut every tablet has a new address, none is known, and Omar
// waits for as long as the guessing runs. It opens nothing by itself: the password is still checked, and the shop PC keeps
// only its fingerprint. The cloud's login takes no notice of it.
import { newRequestKey } from "./request-key.ts";

const KEY = "fasolya:device";
type Store = Pick<Storage, "getItem" | "setItem">;

/** The name, made at the first call. Null where the browser keeps nothing (private mode, storage switched off): the login
 *  goes on without it, as before. */
export function deviceName(store: Store | null = typeof localStorage === "undefined" ? null : localStorage): string | null {
  try {
    if (!store) return null;
    const kept = store.getItem(KEY);
    if (kept && /^[A-Za-z0-9_-]{16,64}$/.test(kept)) return kept;
    const made = newRequestKey();   // crypto.getRandomValues: it works on the emergency page too, which is plain http
    store.setItem(KEY, made);
    return made;
  } catch { return null; }
}
