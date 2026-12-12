// apps/website/app/root.tsx — the page every fasolya.com screen sits in, in the language its address names (site.ts):
// <html> carries that language and direction from the first byte, so Google and a shared link read the right one. Before
// the first frame: the theme CSS, the motion tokens and the boot script (the theme this browser chose last, and the
// address's language), so nothing flashes (CLAUDE.md section 6). The Arabic address also sends a visitor to their own
// language's address: the one they chose before, or on a first visit their device's (first-language.ts). Last, on the
// live address only, Google Analytics (analytics.ts).
import type { ReactNode } from "react";
import "@fasolya/ui/base.css";
import "./website.css";
import { themesCss } from "@fasolya/ui/theme";
import { motionCss } from "@fasolya/ui/motion";
import { bootScript } from "@fasolya/ui/boot";
import { LANGUAGES, type Language } from "@fasolya/ui/i18n";
import themes from "../themes/index.ts";
import { Providers } from "./providers.tsx";
import { siteData, SITE_LANGUAGES } from "./site.ts";
import { analyticsScript } from "./analytics.ts";
import { firstLanguageScript } from "./first-language.ts";

const css = [motionCss(), themesCss(themes)].join("\n");
const analytics = analyticsScript();

/** Only on the Arabic address: a visitor goes to the language they chose before on this browser, or on a first visit to
 *  their device's own language (first-language.ts); search engines are never sent anywhere, so Google reads the Arabic page. */
const remembered = firstLanguageScript(SITE_LANGUAGES);

export function SiteRoot({ lang, children }: { lang: Language; children: ReactNode }) {
  return (
    // data-theme is set by the boot script before the first frame; this is only its fallback
    <html lang={lang} dir={LANGUAGES[lang].dir} data-theme={themes.defaultLight.id} suppressHydrationWarning>
      <head>
        {lang === "ar" && <script dangerouslySetInnerHTML={{ __html: remembered }} />}
        <style dangerouslySetInnerHTML={{ __html: css }} />
        <script dangerouslySetInnerHTML={{ __html: bootScript(themes, lang) }} />
        <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: siteData(lang) }} />
        {analytics && <script dangerouslySetInnerHTML={{ __html: analytics }} />}
      </head>
      <body><Providers lang={lang}>{children}</Providers></body>
    </html>
  );
}
