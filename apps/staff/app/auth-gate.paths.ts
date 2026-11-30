// apps/staff/app/auth-gate.paths.ts — the only pages a device that is not signed in may see, and which addresses are not
// a Fasolya app at all (auth-gate.tsx). Its own file so it can be tested without the browser.

// the login, the page an address that is not a Fasolya app is sent to (it has nobody to log in), and a shop PC's setup
// page (nobody can log in on a PC before it is paired and has copied its business: CLAUDE.md section 2, Installation and
// pairing; the page asks with a staff member's own login, which the cloud checks)
const OPEN = ["/login", "/unknown-address", "/setup"];

/** True for the login, the unknown-address and the setup page only; every other address (previews, a mistyped address)
 *  needs a login. */
export const isOpenPage = (path: string) => OPEN.some((p) => path === p || path.startsWith(`${p}/`));

/** The page an unknown address is sent to (app/unknown-address/). */
export const UNKNOWN_ADDRESS_PAGE = "/unknown-address/";

/** True for <name>.fasolya.com when <name> is not a business type (foo.fasolya.com, restaurnt.fasolya.com): it is not a
 *  Fasolya app, so it shows "Page not found" with a link to fasolya.com (owner, 2026-11-29). Never for a type's address
 *  (restaurant.fasolya.com: the type is the first part), a shop's own
 *  <slug>.local.fasolya.com (its type is its business's), or an address off fasolya.com (localhost while developing).
 *  `types` is every type's name (business-types/index.ts), passed in so this stays a plain function. */
export function isUnknownAddress(host: string, types: readonly string[]): boolean {
  const h = host.toLowerCase().replace(/\.$/, "");
  if (!h.endsWith(".fasolya.com") || h.endsWith(".local.fasolya.com")) return false;
  return !types.includes(h.split(".")[0]);
}
