"use client";
// apps/staff/app/allowed.tsx — what this login may not do on the page shown, the same way on every staff page (owner,
// 2026-12-09: "show a warning about what the user can't do … for all pages, so each page behaves the same way").
// Each page marks in its <page>.help.ts the permission each button needs (HelpEntry.needs, help.ts) and calls
// usePageAllowed(itsHelp) from its logic hook. It reads once what the login holds (staff.allowed; the owner holds all), and:
//   - every shared Button and Switch whose help id needs what the login lacks is faded (NotAllowedProvider, shared/ui/allowed.ts);
//   - one line under the top bar names what it lacks: "Your login can't: Receive stock · Pay suppliers. Ask the owner if you
//     need it." (NotAllowedLine, drawn by StaffShell).
// Until it is known the marked buttons stay faded and no line shows; if the read fails nothing is faded: the database still
// checks every action. Why: buttons that only looked usable let a waiter fill a whole window, then answered "no permission";
// and a faded button with no reason looks like one waiting for something else on the page.
import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import { Lock } from "lucide-react";
import { useServices } from "@fasolya/services/services";
import { withTimeout } from "@fasolya/services/errors";
import { pickText } from "@fasolya/services/text";
import type { PageHelp } from "@fasolya/ui/help";
import { NotAllowedProvider } from "@fasolya/ui/allowed";
import { Icon } from "@fasolya/ui/components/Icon";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { useLanguage, useT } from "@fasolya/ui/language";
import { useSession } from "./session.tsx";
import { useOnReturn } from "./on-return.ts";
import styles from "./staff-shell.module.css";
import { NONE, pageAllowed, type Known, type Page } from "./allowed.rules.ts";

// two contexts: pages hold only the setter, which never changes, so a page is not drawn again (and does not set it again)
// each time the shell's answer changes
const Shown = createContext<Page>(NONE);
const Show = createContext<((key: object, page: Page | null) => void) | null>(null);

/** Holds the page shown's answer for StaffShell; one per app (providers.tsx). */
export function AllowedStore({ children }: { children: ReactNode }) {
  const [shown, setShown] = useState<{ key: object; page: Page } | null>(null);
  // a page leaving clears only its own answer, never the next page's
  const show = useCallback((key: object, page: Page | null) => setShown((now) => (page ? { key, page } : now?.key === key ? null : now)), []);
  return <Show.Provider value={show}><Shown.Provider value={shown?.page ?? NONE}>{children}</Shown.Provider></Show.Provider>;
}

type Read = Known & { who: string };

/** Called by a page's logic hook with the page's help. `can(code)`: for a page's own parts that are not a shared Button or
 *  Switch (Inventory's stock-out rows). */
export function usePageAllowed(help: PageHelp): { can: (code: string) => boolean } {
  const { session } = useSession();
  const { db } = useServices();
  const show = useContext(Show);
  const who = session ? `${session.idBusiness}:${session.idStaff}` : null;
  const [read, setRead] = useState<Read | null>(null);
  const [tick, setTick] = useState(0);
  useEffect(() => {
    if (!session) return;
    const me = `${session.idBusiness}:${session.idStaff}`;
    if (session.isOwner) { setRead({ who: me, all: true }); return; }
    let live = true;
    void withTimeout(db.staff.allowed(session.idStaff)).then(
      (r) => { if (live) setRead({ who: me, list: r.list, held: new Set(r.held) }); },
      // on an initial failure nothing is faded (the database still checks); on a quiet return refresh, keep what was already known
      () => { if (live) setRead((prev) => (prev && prev.who === me ? prev : { who: me, all: true })); });
    return () => { live = false; };
  }, [db, session, tick]);
  useOnReturn(() => { if (session && !session.isOwner) setTick((n) => n + 1); });
  const known = read && read.who === who ? read : null;   // another person signed in on this tablet: read again
  const page = useMemo(() => pageAllowed(help, known), [help, known]);
  useEffect(() => {
    if (!show) return;
    const key = {};
    show(key, page);
    return () => show(key, null);
  }, [show, page]);
  const can = useCallback((code: string) => !!known && ("all" in known || known.held.has(code)), [known]);
  return { can };
}

/** StaffShell's frame: fades the page's marked buttons everywhere on it, the top bar and the phone's action bar included. */
export function NotAllowed({ children }: { children: ReactNode }) {
  return <NotAllowedProvider value={useContext(Shown).blocked}>{children}</NotAllowedProvider>;
}

/** The line under the top bar naming what this login lacks here; slides in once known (STRICT SCREEN RULES 8). */
export function NotAllowedLine() {
  const t = useT();
  const { language } = useLanguage();
  const page = useContext(Shown);
  const words = [...page.missing.map((n) => pickText(n, language)), ...(page.ownerOnly ? [t("not_allowed.owner")] : [])];
  return (
    <Reveal show={words.length > 0}>
      <p className={styles.notice} role="note"><Icon icon={Lock} size={15} />
        <span>{t("not_allowed.line", { list: words.join(" · ") })}</span></p>
    </Reveal>
  );
}
