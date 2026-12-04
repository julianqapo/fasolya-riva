// apps/staff/app/login/login.next.ts — where the login page sends a person after they log in. Its own file so it can
// be tested without the browser.

const HERE = "https://restaurant.fasolya.com";   // any address does: only "does it stay on it?" is asked

/** The page in ?next= when it is a page of this app (never another site), else home. Why: a link saying
 *  ?next=https://evil.example must not send a person who just logged in to another site. The browser's own reading of the link
 *  decides, never its first letters: a hidden tab ("/<tab>/evil.example") passes those and still opens the other site. */
export function nextPage(search: string, home: string): string {
  const n = new URLSearchParams(search).get("next");
  if (!n?.startsWith("/")) return home;
  try {
    const u = new URL(n, HERE), path = u.pathname + u.search + u.hash;
    return u.origin === HERE && !path.startsWith("//") ? path : home;   // "/.//evil.example" stays here but reads as //evil.example
  } catch { return home; }
}
