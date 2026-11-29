// apps/website/app/layout.tsx — the page every fasolya.com screen sits in. Before the first frame: the theme CSS, the
// motion tokens and the boot script (the theme and language this browser chose last, on <html>), so nothing flashes
// (CLAUDE.md section 6). The brand logo (coffee beans) on the browser tab; files made by shared/ui/brand/make.py.
import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";
import "@fasolya/ui/base.css";
import "./website.css";
import { themesCss } from "@fasolya/ui/theme";
import { motionCss } from "@fasolya/ui/motion";
import { bootScript } from "@fasolya/ui/boot";
import themes from "../themes/index.ts";
import { Providers } from "./providers.tsx";

// the words Google and a shared link show; in Arabic, the apps' default language (the page itself follows the visitor's)
export const metadata: Metadata = {
  metadataBase: new URL("https://fasolya.com"),
  title: "Fasolya — تطبيق واحد لإدارة مطعمك",
  description: "الطلبات والمطبخ والمخزون والربح الدقيق، وتطبيق لزبائنك. الشهر الأول مجاني، بلا بطاقة وبلا كلمة سر.",
  applicationName: "Fasolya",
  icons: { icon: "/icon.svg", apple: "/apple-touch-icon.png" },
  openGraph: { type: "website", siteName: "Fasolya", url: "https://fasolya.com/", images: ["/icon-512.png"] },
};
export const viewport: Viewport = { width: "device-width", initialScale: 1, viewportFit: "cover" };

const css = [motionCss(), themesCss(themes)].join("\n");

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    // lang, dir and data-theme are set by the boot script before the first frame; these are only its fallback
    <html lang="ar" dir="rtl" data-theme={themes.defaultLight.id} suppressHydrationWarning>
      <head>
        <style dangerouslySetInnerHTML={{ __html: css }} />
        <script dangerouslySetInnerHTML={{ __html: bootScript(themes) }} />
      </head>
      <body><Providers>{children}</Providers></body>
    </html>
  );
}
