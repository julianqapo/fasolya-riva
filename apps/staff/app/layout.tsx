// apps/staff/app/layout.tsx — the page every staff screen sits in. Before the first frame: the theme CSS, the motion
// tokens and the boot script (remembered theme and language on <html>; boot.ts), so nothing flashes (CLAUDE.md section 6).
import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";
import "@fasolya/ui/base.css";
import "./staff.css";
import themes from "../themes/index.ts";
import { Providers } from "./providers.tsx";
import { APP_TYPE } from "../business-types/current.ts";
import { boot, css } from "./boot.ts";

// the installed app's name, icon and colours (CLAUDE.md section 6: one manifest per business type, chosen by the
// address): these three paths are the same on every address, and each address is given its own type's file from
// public/types/<type>/ (vercel.json; next.config.ts while developing). The icons are the type's own logo, made by
// shared/ui/brand/make.py (ui-instructions.txt section 1).
// robots: no page of the staff app is shown in search (<type>.fasolya.com, and a shop PC's address): owners find Fasolya
// at fasolya.com, which links here. Why: the same words on two sites split their place in Google's results, and a staff
// page found in a search only opens a login.
export const metadata: Metadata = {
  title: "Fasolya",
  robots: { index: false, follow: false },
  manifest: "/manifest.webmanifest",
  icons: { icon: "/icon.svg", apple: "/apple-touch-icon.png" },
  appleWebApp: { capable: true, title: "Fasolya", statusBarStyle: "default" },
};
export const viewport: Viewport = { width: "device-width", initialScale: 1, viewportFit: "cover",
  themeColor: [{ media: "(prefers-color-scheme: light)", color: "#FFFFFF" }, { media: "(prefers-color-scheme: dark)", color: "#0B0D12" }] };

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
