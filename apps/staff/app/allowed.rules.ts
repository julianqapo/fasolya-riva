// apps/staff/app/allowed.rules.ts — the plain rule behind allowed.tsx, apart so a test can run it: from the permission each
// button of a page needs (HelpEntry.needs) and what the login holds, which buttons to fade and what the page's line names.
import type { Permission } from "@fasolya/services/staff";
import type { LocalText } from "@fasolya/services/text";
import { gatesOf, OWNER, type PageHelp } from "@fasolya/ui/help";

/** The page shown: the help ids to fade, and what to name in the line (the owner's own actions said apart). */
export type Page = { blocked: ReadonlySet<string>; missing: LocalText[]; ownerOnly: boolean };
export const NONE: Page = { blocked: new Set(), missing: [], ownerOnly: false };
export type Known = { all: true } | { list: Permission[]; held: ReadonlySet<string> };

/** Pure: what to fade and what to name, from the page's marks and what the login holds (null: not known yet). */
export function pageAllowed(help: PageHelp, read: Known | null): Page {
  const gates = gatesOf(help);
  const can = (code: string) => !!read && ("all" in read || read.held.has(code));
  const ok = (needs: string[]) => needs.some(can);
  const blocked = new Set([...gates.buttons].filter(([, needs]) => !ok(needs)).map(([id]) => id));
  if (!read || "all" in read) return { blocked, missing: [], ownerOnly: false };
  const lacking = [...gates.buttons.values(), ...(gates.page.length ? [gates.page] : [])].filter((n) => !ok(n));
  const codes = [...new Set(lacking.flat())];
  return { blocked, ownerOnly: codes.includes(OWNER),
    missing: read.list.filter((p) => codes.includes(p.code)).map((p) => p.name) };
}

