"use client";
// apps/staff/app/global-error.tsx — the last error boundary (CLAUDE.md section 9): when what every page sits in crashes
// (the providers in layout.tsx, or the shell while error.tsx draws it), Next.js shows this page in place of the whole
// app. Nothing from layout.tsx is left, so it brings its own <html>, the theme's colours (boot.ts, the same as
// layout.tsx) and the remembered language (the shared LanguageProvider), and says "Something went wrong" with Try again,
// which reloads the app. Why: without it the staff got Next.js's own bare error page, in English, with no way back.
import { useEffect } from "react";
import { TriangleAlert } from "lucide-react";
import "@fasolya/ui/base.css";
import "./staff.css";
import { LanguageProvider, useT } from "@fasolya/ui/language";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import themes from "../themes/index.ts";
import { APP_TYPE } from "../business-types/current.ts";
import { boot, css } from "./boot.ts";
import styles from "./error.module.css";

export default function GlobalError({ error }: { error: Error & { digest?: string } }) {
  useEffect(() => {
    console.error("[staff] the app crashed", error);   // for the developer (CLAUDE.md section 9)
    new Function(boot)();   // the theme and language remembered on this device, put on <html>
  }, [error]);
  return (
    <html lang="ar" dir="rtl" data-theme={themes[APP_TYPE].defaultLight.id} suppressHydrationWarning>
      <head>
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <style dangerouslySetInnerHTML={{ __html: css }} />
      </head>
      <body><LanguageProvider businessType={APP_TYPE}><Crashed /></LanguageProvider></body>
    </html>
  );
}

function Crashed() {
  const t = useT();
  const touch = useLayoutClass() !== "desktop";
  return (
    <div className={`${styles.box} ${styles.full}`} role="alert">
      <span className={styles.icon}><Icon icon={TriangleAlert} size={26} /></span>
      <b className={styles.title}>{t("crashed.title")}</b>
      <p className={styles.line}>{t("crashed.sub")}</p>
      <Button touch={touch} variant="primary" data-help="crashed-retry" onClick={() => location.reload()}>{t("try_again")}</Button>
    </div>
  );
}
