"use client";
// apps/customer/app/global-error.tsx — the last error boundary (CLAUDE.md section 9): when what every page sits in crashes
// (the providers in layout.tsx, or the frame while error.tsx draws it), Next.js shows this page in place of the whole app.
// Nothing from layout.tsx is left, so it brings its own <html>, the theme's colours and the remembered language (the same
// boot script layout.tsx runs before the first frame), and says "Something went wrong" with Try again, which reloads the
// app. Why: without it the customer got Next.js's own bare error page, in English, with no way back.
import { useEffect, useState } from "react";
import { TriangleAlert } from "lucide-react";
import "@fasolya/ui/base.css";
import "./customer.css";
import { themesCss } from "@fasolya/ui/theme";
import { motionCss } from "@fasolya/ui/motion";
import { bootScript } from "@fasolya/ui/boot";
import { createTranslator, DEFAULT_LANGUAGE, LANGUAGES, type Language } from "@fasolya/ui/i18n";
import themes from "../themes/index.ts";
import { Button, Empty } from "./ui.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku } as const;
const css = [motionCss(), themesCss(themes)].join("\n");

export default function GlobalError({ error }: { error: Error & { digest?: string } }) {
  const [language, setLanguage] = useState<Language>(DEFAULT_LANGUAGE);
  useEffect(() => {
    console.error("[customer] the app crashed", error);   // for the developer (CLAUDE.md section 9)
    new Function(bootScript(themes))();   // the theme, language and direction remembered on this device, put on <html>
    const lang = document.documentElement.lang;
    if (lang in LANGUAGES) setLanguage(lang as Language);
  }, [error]);
  const t = createTranslator(WORDS[language]);
  return (
    <html lang={language} dir={LANGUAGES[language].dir} data-theme={themes.defaultLight.id} suppressHydrationWarning>
      <head><style dangerouslySetInnerHTML={{ __html: css }} /></head>
      <body style={{ height: "100dvh", margin: 0, background: "var(--bg-surface)" }}>
        <Empty icon={TriangleAlert} title={t("crashed.title")} line={t("crashed.sub")}
          action={<Button touch variant="primary" data-help="crashed-retry" onClick={() => location.reload()}>{t("try_again")}</Button>} />
      </body>
    </html>
  );
}
