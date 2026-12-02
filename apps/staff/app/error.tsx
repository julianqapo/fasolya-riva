"use client";
// apps/staff/app/error.tsx — the error boundary of every staff page (CLAUDE.md section 9: if one page crashes, it shows
// "Something went wrong" with Try again, and the rest of the app keeps working). Next.js shows it in place of the page
// that crashed, inside the app's providers, so the login, the language and the theme stay. It draws the staff shell with
// its side menu, so the waiter can still open another page, and Try again draws the page again. Why: without it, one
// broken page showed Next.js's own bare error page in English and the side menu was gone.
// If the shell itself is what crashed, this page fails too and global-error.tsx takes over.
import { useEffect } from "react";
import { TriangleAlert } from "lucide-react";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { Button } from "@fasolya/ui/components/Button";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import { StaffShell } from "./staff-shell.tsx";
import { staffNav } from "../business-types/nav.ts";
import { crashedHelp } from "./error-help.ts";
import styles from "./error.module.css";

export default function PageError({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  // a crash nobody foresaw: logged for the developer, so it gets its own handling next time (CLAUDE.md section 9)
  useEffect(() => { console.error("[staff] a page crashed", error); }, [error]);
  const touch = useLayoutClass() !== "desktop";
  const { language } = useLanguage();
  const t = useT();
  return (
    <StaffShell nav={staffNav(t, "")} title={t("crashed.title")} subtitle={t("crashed.sub")} t={t}
      headerActions={<HelpButton help={crashedHelp} t={t} rtl={LANGUAGES[language].dir === "rtl"} />}>
      <div className={styles.box} role="alert">
        <span className={styles.icon}><Icon icon={TriangleAlert} size={26} /></span>
        <p className={styles.line}>{t("crashed.line")}</p>
        <Button touch={touch} variant="primary" data-help="crashed-retry" onClick={reset}>{t("try_again")}</Button>
      </div>
    </StaffShell>
  );
}
