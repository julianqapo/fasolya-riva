"use client";
// apps/staff/app/(shared)/layout.tsx — the guard of every signed-in page (CLAUDE.md section 2, How each app is served:
// the login check runs in the browser, there is no server). Until the login is known it shows a loading screen, so no
// page flashes; a device that is not signed in goes to the login page and comes back after; a business of another type
// is told which address is theirs (the type never changes, CLAUDE.md section 1).
import { useEffect, type ReactNode } from "react";
import { usePathname, useRouter } from "next/navigation";
import { useT } from "@fasolya/ui/language";
import { Button } from "@fasolya/ui/components/Button";
import { useSession } from "../session.tsx";
import { APP_TYPE } from "../../business-types/current.ts";
import styles from "./guard.module.css";

export default function SignedInLayout({ children }: { children: ReactNode }) {
  const { session, ready, signOut } = useSession();
  const router = useRouter();
  const pathname = usePathname();
  const t = useT();
  useEffect(() => {
    if (ready && !session) router.replace(`/login/?next=${encodeURIComponent(pathname)}`);
  }, [ready, session, router, pathname]);

  if (!ready || !session) {
    return <div className={styles.screen} role="status" aria-live="polite"><span className={styles.spinner} aria-hidden />{t("loading")}</div>;
  }
  if (session.business.type !== APP_TYPE) {
    return (
      <div className={styles.screen} role="alert">
        <p>{t("wrong_type", { address: `${session.business.type}.fasolya.com` })}</p>
        <Button onClick={() => void signOut()}>{t("sign_out")}</Button>
      </div>
    );
  }
  return children;
}
