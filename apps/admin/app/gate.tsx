"use client";
// apps/admin/app/gate.tsx — the one guard of the whole admin app (the app is plain files, so the check runs in the browser,
// as the staff app's auth-gate.tsx). A device with no admin signed in sees nothing but the login page; the login page with an
// admin signed in goes on to the Overview. While it could not be read who is signed in (no internet), it says so with Try
// again, never the login page. Built into the root, so a new page can never be left open by forgetting a guard.
import { useEffect, type ReactNode } from "react";
import { usePathname, useRouter } from "next/navigation";
import { TriangleAlert } from "lucide-react";
import { retryHelps } from "@fasolya/services/errors";
import { useT } from "@fasolya/ui/language";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { OBVIOUS } from "@fasolya/ui/help";
import { useSession } from "./session.tsx";
import { APP_WORDS } from "./words.ts";
import styles from "./gate.module.css";

const LOGIN = "/login/";

export function Gate({ children }: { children: ReactNode }) {
  const { session, ready, failed, retry } = useSession();
  const router = useRouter();
  const pathname = usePathname();
  const t = useT(APP_WORDS);
  const touch = useLayoutClass() !== "desktop";
  const onLogin = pathname.startsWith(LOGIN.slice(0, -1));
  useEffect(() => {
    if (!ready) return;
    if (!session && !onLogin) router.replace(LOGIN);
    if (session && onLogin) router.replace("/overview/");
  }, [ready, session, onLogin, router]);

  if (ready && (session ? !onLogin : onLogin)) return children;
  if (failed) return (
    <div className={styles.screen} role="alert">
      <Icon icon={TriangleAlert} size={26} />
      <p>{t(`error.${failed}`) === `error.${failed}` ? t("error.UNKNOWN") : t(`error.${failed}`)}</p>
      {retryHelps(failed) && <Button touch={touch} variant="primary" data-help={OBVIOUS} onClick={retry}>{t("try_again")}</Button>}
    </div>
  );
  return <Placeholder label={t("loading")} />;
}

/** While the login is read: placeholder shapes of the app's frame, gently pulsing (STRICT SCREEN RULES 23). */
function Placeholder({ label }: { label: string }) {
  return (
    <div className={styles.boot} role="status" aria-live="polite">
      <span className={styles.hidden}>{label}</span>
      <div className={styles.bootSide} aria-hidden>
        <span className={styles.bootRow}><Skeleton width={36} height={36} radius={10} /><Skeleton height={14} radius={6} /></span>
        {Array.from({ length: 6 }, (_, i) => (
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
