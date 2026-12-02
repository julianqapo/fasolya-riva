// apps/staff/app/layout.tsx — the page every staff screen sits in. Before the first frame: the theme CSS, the motion
// tokens and the boot script (remembered theme and language on <html>; boot.ts), so nothing flashes (CLAUDE.md section 6).
import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";
import "@fasolya/ui/base.css";
import themes from "../themes/index.ts";
import { Providers } from "./providers.tsx";
import { APP_TYPE } from "../business-types/current.ts";
import { boot, css } from "./boot.ts";

// the installed app's name, icon and colours (CLAUDE.md section 6: one manifest per business type, chosen by the
// address): these three paths are the same on every address, and each address is given its own type's file from
// public/types/<type>/ (vercel.json; next.config.ts while developing). The icons are the type's own logo, made by
// shared/ui/brand/make.py (ui-instructions.txt section 1).
export const metadata: Metadata = {
  title: "Fasolya",
  manifest: "/manifest.webmanifest",
  icons: { icon: "/icon.svg", apple: "/apple-touch-icon.png" },
  appleWebApp: { capable: true, title: "Fasolya", statusBarStyle: "default" },
};
export const viewport: Viewport = { width: "device-width", initialScale: 1, viewportFit: "cover",
  themeColor: [{ media: "(prefers-color-scheme: light)", color: "#F2F2F7" }, { media: "(prefers-color-scheme: dark)", color: "#000000" }] };

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    // lang, dir and data-theme are set by the boot script before the first frame; these are only its fallback
    <html lang="ar" dir="rtl" data-theme={themes[APP_TYPE].defaultLight.id} suppressHydrationWarning>
      <head>
        <style dangerouslySetInnerHTML={{ __html: css }} />
        <script dangerouslySetInnerHTML={{ __html: boot }} />
      </head>
      <body><Providers>{children}</Providers></body>
    </html>
  );
}
