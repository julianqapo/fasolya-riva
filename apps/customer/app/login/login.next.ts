// apps/customer/app/login/login.next.ts — where the login page sends a person after they log in: the page that sent
// them here (a place they wanted to order from), or Places; and which Face ID answer starts a new account. Its own file so
// it can be tested without the browser.

const HERE = "https://go.fasolya.com";   // any address does: only "does it stay on it?" is asked

/** The page in ?next= when it is a page of this app (never another site), else home. Why: a link saying
 *  ?next=https://evil.example must not send a person who just logged in to another site. The browser's own address reader
 *  decides, not the first letters: it drops a tab, so "/<tab>/evil.example" is //evil.example, another site. */
export function nextPage(search: string, home = "/"): string {
  const n = new URLSearchParams(search).get("next");
  if (!n?.startsWith("/")) return home;
  try {
    const u = new URL(n, HERE), path = u.pathname + u.search + u.hash;
    return u.origin === HERE && !path.startsWith("//") ? path : home;   // "/.//evil.example" stays here but reads as //evil.example
  } catch { return home; }
}

/** "Use Face ID or fingerprint" found no passkey of ours on this phone (PASSKEY_CANCELLED: the phone says the same when Face ID
 *  is closed): a new account starts, its passkey saved at Start (PASSKEY SIGN-UP RULE). Any other failure is said, never
 *  answered with a new account: no internet, Face ID off on the project, a removed passkey. */
export const startsAccount = (code: string) => code === "PASSKEY_CANCELLED";

/** A nickname is at most 30 characters (register_customer refuses longer: INVALID_VALUE). */
export const nicknameOk = (n: string) => n.trim().length <= 30;
