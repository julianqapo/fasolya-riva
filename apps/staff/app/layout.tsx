// apps/staff/app/layout.tsx — the page every staff screen sits in. Before the first frame: the theme CSS, the motion
// tokens and the boot script (remembered theme and language on <html>), so nothing flashes (CLAUDE.md section 6).
import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";
import { Plus_Jakarta_Sans } from "next/font/google";
import "@fasolya/ui/base.css";
import { themesCss } from "@fasolya/ui/theme";
import { motionCss } from "@fasolya/ui/motion";
import { bootScript } from "@fasolya/ui/boot";
import themes from "../themes/index.ts";
import { Providers } from "./providers.tsx";

export const metadata: Metadata = { title: "Fasolya" };
export const viewport: Viewport = { width: "device-width", initialScale: 1, viewportFit: "cover" };

// the app's font (the bright look, 2026-11-27): Next.js downloads it when the app is built and serves it with the app's
// own files, so the shop PC needs no internet for it; Arabic, Syriac and Kurdish letters fall back to the system's fonts
const sans = Plus_Jakarta_Sans({ subsets: ["latin"], weight: ["400", "500", "600", "700", "800"], variable: "--font-sans", display: "swap" });

const css = [motionCss(), ...Object.values(themes).map(themesCss)].join("\n");

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    // lang, dir and data-theme are set by the boot script before the first frame; these are only its fallback
    <html lang="ar" dir="rtl" data-theme={themes.restaurant.defaultLight.id} className={sans.variable} suppressHydrationWarning>
      <head>
        <style dangerouslySetInnerHTML={{ __html: css }} />
        <script dangerouslySetInnerHTML={{ __html: bootScript(themes.restaurant) }} />
      </head>
      <body><Providers>{children}</Providers></body>
    </html>
  );
}
