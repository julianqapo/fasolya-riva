// apps/website/app/og.png/route.tsx — fasolya.com/og.png, the picture a shared link to fasolya.com shows (WhatsApp, X, LinkedIn, Google
// Discover): 1200×630, the size every one of them draws whole. Made once when the site is built, from the brand logo
// (shared/ui/brand/make.py), so it changes with the logo. Why: the 512px square logo was cut to a strip in the wide card.
// Its own address ending in .png (site.ts names it on every page), since a file without one may be served as
// unknown bytes, which link readers skip. Only Latin words: the picture's maker has no Arabic font, and one picture serves all four languages.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { ImageResponse } from "next/og";

export const dynamic = "force-static";
const size = { width: 1200, height: 630 };

// the light theme's canvas, text and accent (apps/website/themes): a picture has no CSS variables to read
const CANVAS = "#F2F2F7", TEXT = "#1D1D1F", ACCENT = "#CC4B0B";

export function GET() {
  const logo = readFileSync(join(process.cwd(), "../../shared/ui/brand/brand-light-rounded.svg")).toString("base64");
  return new ImageResponse(
    <div style={{ width: "100%", height: "100%", display: "flex", alignItems: "center", justifyContent: "center", gap: 64, background: CANVAS }}>
      <img src={`data:image/svg+xml;base64,${logo}`} width={300} height={300} alt="" />
      <div style={{ display: "flex", flexDirection: "column", gap: 12 }}>
        <div style={{ fontSize: 120, fontWeight: 700, color: TEXT, letterSpacing: -3 }}>Fasolya</div>
        <div style={{ fontSize: 44, color: ACCENT }}>fasolya.com</div>
      </div>
    </div>,
    size,
  );
}
