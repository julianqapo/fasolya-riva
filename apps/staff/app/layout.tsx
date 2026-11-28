// apps/staff/app/layout.tsx — the page every staff screen sits in. Before the first frame: the theme CSS, the motion
// tokens and the boot script (remembered theme and language on <html>), so nothing flashes (CLAUDE.md section 6).
import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";
import "@fasolya/ui/base.css";
import { themesCss } from "@fasolya/ui/theme";
import { motionCss } from "@fasolya/ui/motion";
import { bootScript } from "@fasolya/ui/boot";
import themes from "../themes/index.ts";
import { Providers } from "./providers.tsx";
import { APP_TYPE } from "../business-types/current.ts";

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

const css = [motionCss(), ...Object.values(themes).map(themesCss)].join("\n");
// the first frame's theme comes from the themes of the type the address names (restaurant.fasolya.com → the restaurant's),
// read before anything is drawn; an address that names no type uses the app's type (business-types/current.ts)
const boots = Object.entries(themes).map(([type, list]) => `${JSON.stringify(type)}:function(){${bootScript(list)}}`).join(",");
const boot = `(function(){var b={${boots}};(b[location.hostname.split(".")[0].toLowerCase()]||b[${JSON.stringify(APP_TYPE)}])()})()`;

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
