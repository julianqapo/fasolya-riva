// apps/staff/app/local-address.ts — tells whether the staff app was opened on a shop PC (CLAUDE.md section 2, Who talks to
// what: the container picks the adapter from the address). A shop PC's addresses: <slug>.local.fasolya.com (the normal
// one), <slug>-fasolya.local and its LAN address (the emergency page: Local address and HTTPS, step 5), and
// <slug>.local.localhost while developing (shop-pc/server/scripts/dev-setup.sh). Every other address is the cloud.

/** True when this page was opened on a shop PC; false while the page is being built (no window). */
export const onShopPc = () => typeof window !== "undefined" && isShopPcAddress(window.location.hostname);

/** True for a shop PC's address. A LAN address is one of the private ranges (10/8, 172.16/12, 192.168/16): a public
 *  address is never a shop PC. */
export function isShopPcAddress(host: string): boolean {
  const h = host.toLowerCase().replace(/\.$/, "");
  if (/^[a-z0-9-]+\.local\.fasolya\.com$/.test(h) || /^[a-z0-9-]+\.local$/.test(h) || /^[a-z0-9-]+\.local\.localhost$/.test(h)) return true;
  const ip = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(h);
  if (!ip) return false;
  const [a, b] = [Number(ip[1]), Number(ip[2])];
  if ([a, b, Number(ip[3]), Number(ip[4])].some((n) => n > 255)) return false;
  return a === 10 || (a === 172 && b >= 16 && b <= 31) || (a === 192 && b === 168);
}

/** True when a failed ask of the shop PC's status was still answered by the PC: not logged in, the PC without internet, or its
 *  own database restarting or busy. Then it is not "server offline", and its emergency page would not help either (shop-pc-move.tsx
 *  counts only real misses). Example: PostgreSQL restarting for 40 seconds put "keep working on the emergency page" over every
 *  tablet, although the PC answered every ask. */
export const shopPcAnswered = (code: string) =>
  code === "LOGIN_AGAIN" || code === "CLOUD_UNREACHABLE" || code === "DATABASE_AWAY" || code === "DATABASE_BUSY"
  || code === "EMERGENCY_CLOSED" || code === "OTHER_PAGE";
