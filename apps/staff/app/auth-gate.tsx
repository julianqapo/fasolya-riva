"use client";
// apps/staff/app/auth-gate.tsx — the one guard of the whole staff app (CLAUDE.md section 2, How each app is served: the
// login check runs in the browser, there is no server). A device that is not signed in sees nothing but the login page:
// every other address, the previews and an address that does not exist included, shows only the frame's placeholder shapes until the
// login is known, then goes to /login/?next=<that address> and comes back after. Built into the root, so a new page
// can never be left open by forgetting a guard. While it could not be read who is signed in (a weak signal), it says so with Try
// again (not-checked.tsx), never the login page. An address that is not a Fasolya app at all (foo.fasolya.com) goes to
// the unknown-address page first, before any login (owner, 2026-11-29).
import { useEffect, useState, type ReactNode } from "react";
import { usePathname, useRouter } from "next/navigation";
import { useT } from "@fasolya/ui/language";
import { useSession } from "./session.tsx";
import { NotChecked } from "./not-checked.tsx";
import { isOpenPage, isUnknownAddress, UNKNOWN_ADDRESS_PAGE } from "./auth-gate.paths.ts";
import { BUSINESS_TYPES } from "../business-types/index.ts";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import styles from "./auth-gate.module.css";


export function AuthGate({ children }: { children: ReactNode }) {
  const { session, ready, failed } = useSession();
  const router = useRouter();
  const pathname = usePathname();
  const t = useT();
  const open = isOpenPage(pathname);
  // read after the first frame, in the browser only: the files are built without an address, and the first frame must
  // match them; the unknown-address page itself is never sent there again
  const [unknownHost, setUnknownHost] = useState(false);
  useEffect(() => setUnknownHost(isUnknownAddress(window.location.hostname, Object.keys(BUSINESS_TYPES))), []);
  const elsewhere = unknownHost && !pathname.startsWith(UNKNOWN_ADDRESS_PAGE.slice(0, -1));
  useEffect(() => {
    if (elsewhere) router.replace(UNKNOWN_ADDRESS_PAGE);
    else if (!open && ready && !session) router.replace(`/login/?next=${encodeURIComponent(pathname + window.location.search)}`);
  }, [elsewhere, open, ready, session, router, pathname]);

  if (!elsewhere && (open || (ready && session))) return children;
  if (!elsewhere && failed) return <NotChecked reason={failed} />;
  return <BootPlaceholder label={t("loading")} />;
}

/** While the login is read: placeholder shapes of the app's frame (the side menu or the phone's tab bar, the top bar and
 *  a few rows), gently pulsing where they will appear, never a spinner over a bare "Loading…" (STRICT SCREEN RULES 23).
 *  The word stays for screen readers. Drawn by CSS for each screen size: this guard runs before any page picks its view. */
function BootPlaceholder({ label }: { label: string }) {
  return (
    <div className={styles.boot} role="status" aria-live="polite">
      <span className={styles.hidden}>{label}</span>
      <div className={styles.bootSide} aria-hidden>
        <span className={styles.bootRow}><Skeleton width={36} height={36} radius={10} /><Skeleton height={14} radius={6} /></span>
        {Array.from({ length: 9 }, (_, i) => (
          <span key={i} className={styles.bootRow}><Skeleton width={28} height={28} radius={9} /><Skeleton height={12} radius={6} /></span>
        ))}
      </div>
      <div className={styles.bootMain} aria-hidden>
        <div className={styles.bootBar}><Skeleton width={140} height={16} radius={6} /><Skeleton width={220} height={10} radius={5} /></div>
        <div className={styles.bootBody}>{Array.from({ length: 6 }, (_, i) => <Skeleton key={i} height={44} radius={12} />)}</div>
      </div>
      <div className={styles.bootTabs} aria-hidden>{Array.from({ length: 5 }, (_, i) => <Skeleton key={i} width={28} height={28} radius={9} />)}</div>
    </div>
  );
}
