// apps/staff/app/setup/setup.view.shared.ts — the props the three setup views share.
import type { Language } from "@fasolya/ui/i18n";
import type { SetupState } from "./setup.logic.ts";

export type ViewProps = { t: (key: string, vars?: Record<string, string | number>) => string; language: Language; rtl: boolean; s: SetupState };

/** The address staff open on their tablets (owner, 2026-12-05): the secure name while it can be found, since a tablet
 *  installs the app and gets push only there; the PC's number on the Wi-Fi while emergency mode is open, since the name
 *  cannot be found then (the announced .local name beside it for whoever types). "back" means the name works again. A PC
 *  with no emergency mode (a cloud business's) always gets the name. Null before the PC knows its business. */
export function appAddress(st: { slug: string | null; emergency: { name: string; address: string | null; state: "closed" | "open" | "back" } | null } | null):
  { down: boolean; link: string; shown: string; also: string | null } | null {
  const e = st?.emergency;
  if (e?.state === "open" && e.address) return { down: true, link: `http://${e.address}/`, shown: `http://${e.address}`, also: `http://${e.name}` };
  if (!st?.slug) return null;
  return { down: false, link: `https://${st.slug}.local.fasolya.com/`, shown: `https://${st.slug}.local.fasolya.com`, also: null };
}
