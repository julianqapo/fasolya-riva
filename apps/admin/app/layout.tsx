// apps/admin/app/layout.tsx — the page every admin screen sits in. Before the first frame: the theme CSS, the motion tokens
// and the boot script (remembered theme and language on <html>), so nothing flashes (CLAUDE.md section 6).
// robots: never in search (admin.fasolya.com is for Fasolya's own team only; vercel.json says the same in a header).
// The manifest link is written here, not in metadata, so it carries crossOrigin="use-credentials": the browser then fetches the
// install file with the Cloudflare Access login, as it does every other file. Why: without it the browser fetches it with no
// login, Access sends it to its login page, and the app cannot be installed; on an iPhone or iPad no alert notification can
// then arrive (only an installed app gets them). Next.js adds it itself only on Vercel's preview copies.
import type { Metadata, Viewport } from "next";
import type { ReactNode } from "react";
import "@fasolya/ui/base.css";
import { themesCss } from "@fasolya/ui/theme";
import { motionCss } from "@fasolya/ui/motion";
import { bootScript } from "@fasolya/ui/boot";
import themes from "../themes/index.ts";
import { Providers } from "./providers.tsx";

export const metadata: Metadata = {
  title: "Fasolya Admin",
  robots: { index: false, follow: false },
  icons: { icon: "/icon.svg", apple: "/apple-touch-icon.png" },
  appleWebApp: { capable: true, title: "Fasolya Admin", statusBarStyle: "default" },
};
export const viewport: Viewport = { width: "device-width", initialScale: 1, viewportFit: "cover",
  themeColor: [{ media: "(prefers-color-scheme: light)", color: "#F2F2F7" }, { media: "(prefers-color-scheme: dark)", color: "#0B0D12" }] };

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    // lang, dir and data-theme are set by the boot script before the first frame; these are only its fallback
    <html lang="ar" dir="rtl" data-theme={themes.defaultLight.id} suppressHydrationWarning>
      <head>
        <style dangerouslySetInnerHTML={{ __html: [motionCss(), themesCss(themes)].join("\n") }} />
        <script dangerouslySetInnerHTML={{ __html: bootScript(themes) }} />
        <link rel="manifest" href="/manifest.webmanifest" crossOrigin="use-credentials" />
      </head>
      <body><Providers>{children}</Providers></body>
    </html>
  );
}
