"use client";
// apps/staff/app/not-checked.tsx — in place of any page while it is not known who is signed in (auth-gate.tsx): the cloud or
// the shop PC did not answer. It says why and never asks for the login by itself; it goes on by itself once the answer comes
// (session.tsx). "Log in again" is the way out when the cause never passes. Why: a waiter with a weak Wi-Fi opened the app,
// one read failed, and the login page asked for a password they may not have with them.
import { useRef, useState } from "react";
import { WifiOff } from "lucide-react";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { Button } from "@fasolya/ui/components/Button";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import { StaffShell } from "./staff-shell.tsx";
import { staffNav } from "../business-types/nav.ts";
import { useSession } from "./session.tsx";
import { notCheckedHelp } from "./error-help.ts";
import styles from "./error.module.css";

/** `reason`: the message of what went wrong (error.OFFLINE, error.TIMEOUT, …). */
export function NotChecked({ reason }: { reason: string }) {
  const { retry, signOut } = useSession();
  const [busy, setBusy] = useState<"retry" | "login" | null>(null);
  const busyRef = useRef(false);
  const run = (what: "retry" | "login", work: () => Promise<void>) => {
    if (busyRef.current) return;
    busyRef.current = true; setBusy(what);
    void work().catch(() => undefined).finally(() => { busyRef.current = false; setBusy(null); });
  };
  const touch = useLayoutClass() !== "desktop";
  const { language } = useLanguage();
  const t = useT();
  return (
    <StaffShell nav={staffNav(t, "")} title={t("signin_check.title")} subtitle={t("signin_check.sub")} t={t}
      headerActions={<HelpButton help={notCheckedHelp} t={t} rtl={LANGUAGES[language].dir === "rtl"} />}>
      <div className={styles.box} role="alert">
        <span className={styles.icon}><Icon icon={WifiOff} size={26} /></span>
        <p className={styles.line}>{t(reason)}</p>
        <div className={styles.actions}>
          <Button touch={touch} data-help="signin-again" loading={busy === "login"} disabled={!!busy} onClick={() => run("login", signOut)}>{t("move.moved.login")}</Button>
          <Button touch={touch} variant="primary" data-help="signin-retry" loading={busy === "retry"} disabled={!!busy} onClick={() => run("retry", retry)}>{t("try_again")}</Button>
        </div>
      </div>
    </StaffShell>
  );
}
