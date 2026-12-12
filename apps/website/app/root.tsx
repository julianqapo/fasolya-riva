// apps/website/app/root.tsx — the page every fasolya.com screen sits in, in the language its address names (site.ts):
// <html> carries that language and direction from the first byte, so Google and a shared link read the right one. Before
// the first frame: the theme CSS, the motion tokens and the boot script (the theme this browser chose last, and the
// address's language), so nothing flashes (CLAUDE.md section 6). The Arabic address also sends a visitor who chose another
// language before to that language's address, as the site did when the language lived only in the browser. Last, on the
// live address only, Google Analytics (analytics.ts).
import type { ReactNode } from "react";
import "@fasolya/ui/base.css";
import "./website.css";
import { themesCss } from "@fasolya/ui/theme";
import { motionCss } from "@fasolya/ui/motion";
import { bootScript, STORAGE } from "@fasolya/ui/boot";
import { LANGUAGES, type Language } from "@fasolya/ui/i18n";
import themes from "../themes/index.ts";
import { Providers } from "./providers.tsx";
import { siteData, SITE_LANGUAGES } from "./site.ts";
import { analyticsScript } from "./analytics.ts";

const css = [motionCss(), themesCss(themes)].join("\n");
const analytics = analyticsScript();

/** Only on the Arabic address, and only for a choice this browser made itself: Google remembers nothing, so it always
 *  reads the Arabic page there. */
const remembered = `(function(){try{var s=localStorage.getItem(${JSON.stringify(STORAGE.language)});` +
  `if(s&&s!=="ar"&&${JSON.stringify(SITE_LANGUAGES)}.indexOf(s)>=0)location.replace("/"+s+"/")}catch(e){}})()`;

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
