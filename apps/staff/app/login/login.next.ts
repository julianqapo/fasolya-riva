// apps/staff/app/login/login.next.ts — where the login page sends a person after they log in. Its own file so it can
// be tested without the browser.

/** The page in ?next= when it is a page of this app (never another site), else home. Why: a link saying
 *  ?next=https://evil.example must not send a person who just typed their password to another site. */
export function nextPage(search: string, home: string): string {
  const n = new URLSearchParams(search).get("next");
  return n && n.startsWith("/") && !n.startsWith("//") && !n.startsWith("/\\") ? n : home;
}
