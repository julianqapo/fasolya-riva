"use client";
// apps/admin/app/error.tsx — the error boundary of every admin page (CLAUDE.md section 9: if one page crashes, it shows
// "Something went wrong" with Try again, and the rest of the app keeps working). It draws the admin shell with its side menu,
// so the admin can still open another page; Try again draws the page again. The words are the shared crashed.* ones.
import { useEffect } from "react";
import { TriangleAlert } from "lucide-react";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { Button } from "@fasolya/ui/components/Button";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import type { PageHelp } from "@fasolya/ui/help";
import { AdminShell } from "./admin-shell.tsx";
import { APP_WORDS } from "./words.ts";
import styles from "./error.module.css";

const crashedHelp: PageHelp = { page: "crashed", title: "help.crashed.title", purpose: "help.crashed.purpose",
  steps: ["help.crashed.step.1", "help.crashed.step.2"], notes: [],
  buttons: [{ id: "crashed-retry", title: "try_again", summary: "help.crashed_retry.summary", steps: ["help.crashed_retry.step.1"] }] };

export default function PageError({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  // a crash nobody foresaw: logged for the developer, so it gets its own handling next time (CLAUDE.md section 9)
  useEffect(() => { console.error("[admin] a page crashed", error); }, [error]);
  const touch = useLayoutClass() !== "desktop";
  const { language } = useLanguage();
  const t = useT(APP_WORDS);
  return (
    <AdminShell active="" title={t("crashed.title")} subtitle={t("crashed.sub")} t={t}
      headerActions={<HelpButton help={crashedHelp} t={t} rtl={LANGUAGES[language].dir === "rtl"} />}>
      <div className={styles.box} role="alert">
        <span className={styles.icon}><Icon icon={TriangleAlert} size={26} /></span>
        <p className={styles.line}>{t("crashed.line")}</p>
        <Button touch={touch} variant="primary" data-help="crashed-retry" onClick={reset}>{t("try_again")}</Button>
      </div>
    </AdminShell>
  );
}
