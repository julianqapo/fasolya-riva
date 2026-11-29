// apps/staff/app/unknown-address/unknown-address.address.ts — which address the person typed, to show it back to them.
// Cloudflare sends an unknown address here with ?from=<that address> (docs/staff/unknown-address/README.md); the app
// itself sends it here on that same address, without one. Plain code, so it is tested on its own.

const HOST = /^(?=.{1,253}$)[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$/;

/** The address to show: `from` when it is a real address name, else this page's own address when that one is the
 *  unknown one (`hostIsUnknown`), else nothing. Never anything else from the link: the page shows only a name. */
export function askedAddress(search: string, host: string, hostIsUnknown: boolean): string | null {
  const from = new URLSearchParams(search).get("from")?.toLowerCase().trim() ?? "";
  if (HOST.test(from)) return from;
  return hostIsUnknown ? host.toLowerCase() : null;
}
