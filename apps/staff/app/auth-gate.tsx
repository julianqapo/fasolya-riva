"use client";
// apps/staff/app/auth-gate.tsx — the one guard of the whole staff app (CLAUDE.md section 2, How each app is served: the
// login check runs in the browser, there is no server). A device that is not signed in sees nothing but the login page:
// every other address, the previews and an address that does not exist included, shows only "Loading…" until the
// login is known, then goes to /login/?next=<that address> and comes back after. Built into the root, so a new page
// can never be left open by forgetting a guard.
import { useEffect, type ReactNode } from "react";
import { usePathname, useRouter } from "next/navigation";
import { useT } from "@fasolya/ui/language";
import { useSession } from "./session.tsx";
import { isOpenPage } from "./auth-gate.paths.ts";
import styles from "./auth-gate.module.css";


export function AuthGate({ children }: { children: ReactNode }) {
  const { session, ready } = useSession();
  const router = useRouter();
  const pathname = usePathname();
  const t = useT();
  const open = isOpenPage(pathname);
  useEffect(() => {
    if (!open && ready && !session) router.replace(`/login/?next=${encodeURIComponent(pathname)}`);
  }, [open, ready, session, router, pathname]);

  if (open || (ready && session)) return children;
  return <div className={styles.screen} role="status" aria-live="polite"><span className={styles.spinner} aria-hidden />{t("loading")}</div>;
}
