// apps/customer/app/layout.tsx — the page every customer screen sits in (go.fasolya.com). Before the first frame: the
// theme CSS, the motion tokens and the boot script (remembered theme and language on <html>), so nothing flashes
// (CLAUDE.md section 6). One general app named "Fasolya" (its manifest always starts at go.fasolya.com/).
import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";
import "@fasolya/ui/base.css";
import "./customer.css";
import { themesCss } from "@fasolya/ui/theme";
import { motionCss } from "@fasolya/ui/motion";
import { bootScript } from "@fasolya/ui/boot";
import themes from "../themes/index.ts";
import { Providers } from "./providers.tsx";

// the brand logo (coffee beans) on the browser tab and the home screen; files made by shared/ui/brand/make.py.
// metadataBase: a shared link's preview picture must be a full address (go.fasolya.com, the app's one address: [slug].preview.ts)
export const metadata: Metadata = {
  metadataBase: new URL("https://go.fasolya.com"),
  title: "Fasolya", applicationName: "Fasolya", manifest: "/manifest.webmanifest",
  // what search engines and a shared link say about go.fasolya.com itself (owner, 2026-12-12); a place's page has its own
  // ([slug].preview.ts). Arabic, the app's default, then English, so either reader sees what the app is.
  description: "فاسوليا: اعثر على مطاعم وأماكن قريبة منك، اطلب على الطاولة أو سفري أو توصيل، وقسّم الفاتورة مع أصدقائك. "
    + "Fasolya: find places near you, order at the table, to take away or delivered, and split the bill with friends.",
  openGraph: { title: "Fasolya", siteName: "Fasolya", type: "website", locale: "ar_IQ", url: "https://go.fasolya.com/",
    description: "اعثر على أماكن قريبة منك واطلب من هاتفك · Find places near you and order from your phone" },
  icons: { icon: "/icon.svg", apple: "/apple-touch-icon.png" },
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
