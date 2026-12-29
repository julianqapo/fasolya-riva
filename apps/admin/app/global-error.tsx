"use client";
// apps/admin/app/global-error.tsx — the last error boundary (CLAUDE.md section 9): when what every admin page sits in
// crashes (the providers in layout.tsx, or the shell while error.tsx draws it), Next.js shows this page in place of the
// whole app. Nothing from layout.tsx is left, so it brings its own <html>, the theme's colours and remembered language,
// and says "Something went wrong" with Try again, which reloads the app.
import { useEffect } from "react";
import { TriangleAlert } from "lucide-react";
import "@fasolya/ui/base.css";
import { themesCss } from "@fasolya/ui/theme";
import { motionCss } from "@fasolya/ui/motion";
import { bootScript } from "@fasolya/ui/boot";
import { LanguageProvider, useT } from "@fasolya/ui/language";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import themes from "../themes/index.ts";
import { APP_WORDS } from "./words.ts";
import styles from "./error.module.css";

const css = [motionCss(), themesCss(themes)].join("\n");

export default function GlobalError({ error }: { error: Error & { digest?: string } }) {
  useEffect(() => {
    console.error("[admin] the app crashed", error);   // for the developer (CLAUDE.md section 9)
    new Function(bootScript(themes))();   // the theme and language remembered on this device, put on <html>
  }, [error]);
  return (
    <html lang="ar" dir="rtl" data-theme={themes.defaultLight.id} suppressHydrationWarning>
      <head>
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <style dangerouslySetInnerHTML={{ __html: css }} />
      </head>
      <body><LanguageProvider><Crashed /></LanguageProvider></body>
    </html>
  );
}

function Crashed() {
  const t = useT(APP_WORDS);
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
