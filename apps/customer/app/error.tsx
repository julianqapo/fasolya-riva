"use client";
// apps/customer/app/error.tsx — the error boundary of every customer page (CLAUDE.md section 9: if one page crashes, it
// shows "Something went wrong" with Try again, and the rest of the app keeps working). Next.js shows it in place of the
// page that crashed, inside the app's providers, so the sign-in, the language and the theme stay. It draws the customer
// frame with its tabs, so the customer can still move to another tab, and Try again draws the page again. Why: without
// it, one broken page showed Next.js's own bare error page in English and the tabs were gone.
// If the frame itself is what crashed, this page fails too and global-error.tsx takes over.
import { useEffect } from "react";
import { TriangleAlert } from "lucide-react";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { CustomerShell } from "./customer-shell.tsx";
import { Button, Empty } from "./ui.tsx";
import { crashedHelp } from "./frame-help.ts";
import { withFrame } from "./frame.ts";

const WORDS = withFrame({ en: {}, ar: {}, syr: {}, ku: {} });

export default function PageError({ error, reset }: { error: Error & { digest?: string }; reset: () => void }) {
  // a crash nobody foresaw: logged for the developer, so it gets its own handling next time (CLAUDE.md section 9)
  useEffect(() => { console.error("[customer] a page crashed", error); }, [error]);
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  return (
    <CustomerShell t={t} rtl={LANGUAGES[language].dir === "rtl"} layout={layout} help={crashedHelp} title={t("crashed.title")}
      subtitle={t("crashed.sub")}>
      <Empty icon={TriangleAlert} title={t("load_failed")} line={t("crashed.line")}
        action={<Button touch variant="primary" data-help="crashed-retry" onClick={reset}>{t("try_again")}</Button>} />
    </CustomerShell>
  );
}
