"use client";
// apps/customer/app/global-error.tsx — the last error boundary (CLAUDE.md section 9): when what every page sits in crashes
// (the providers in layout.tsx, or the frame while error.tsx draws it), Next.js shows this page in place of the whole app.
// Nothing from layout.tsx is left, so it brings its own <html>, the theme's colours and the remembered language (the same
// boot script layout.tsx runs before the first frame, and the shared LanguageProvider), and says "Something went wrong"
// with Try again, which reloads the app. Why: without it the customer got Next.js's own bare error page, in English, with
// no way back. The staff app has its own (apps/staff/app/global-error.tsx).
import { useEffect } from "react";
import { TriangleAlert } from "lucide-react";
import "@fasolya/ui/base.css";
import "./customer.css";
import { themesCss } from "@fasolya/ui/theme";
import { motionCss } from "@fasolya/ui/motion";
import { bootScript } from "@fasolya/ui/boot";
import { LanguageProvider, useT } from "@fasolya/ui/language";
import themes from "../themes/index.ts";
import { Button, Empty } from "./ui.tsx";

const css = [motionCss(), themesCss(themes)].join("\n");

export default function GlobalError({ error }: { error: Error & { digest?: string } }) {
  useEffect(() => {
    console.error("[customer] the app crashed", error);   // for the developer (CLAUDE.md section 9)
    new Function(bootScript(themes))();   // the theme and language remembered on this device, put on <html>
  }, [error]);
  return (
    <html lang="ar" dir="rtl" data-theme={themes.defaultLight.id} suppressHydrationWarning>
      <head>
        <meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover" />
        <style dangerouslySetInnerHTML={{ __html: css }} />
      </head>
      <body style={{ height: "100dvh", margin: 0, overflow: "auto", background: "var(--bg-surface)" }}>
        <LanguageProvider><Crashed /></LanguageProvider>
      </body>
    </html>
  );
}

function Crashed() {
  const t = useT();
  return <Empty icon={TriangleAlert} title={t("crashed.title")} line={t("crashed.sub")}
    action={<Button touch variant="primary" data-help="crashed-retry" onClick={() => location.reload()}>{t("try_again")}</Button>} />;
}
