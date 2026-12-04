"use client";
// apps/staff/app/auth-gate.tsx — the one guard of the whole staff app (CLAUDE.md section 2, How each app is served: the
// login check runs in the browser, there is no server). A device that is not signed in sees nothing but the login page:
// every other address, the previews and an address that does not exist included, shows only "Loading…" until the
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
  return <div className={styles.screen} role="status" aria-live="polite"><span className={styles.spinner} aria-hidden />{t("loading")}</div>;
}
