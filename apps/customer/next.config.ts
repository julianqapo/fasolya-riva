// apps/customer/next.config.ts — the customer app runs as a normal Next.js server on the cloud only (CLAUDE.md section 2,
// How each app is served): its business pages (go.fasolya.com/riva) cannot be built ahead of time, since businesses sign
// up every day. The shared design and services packages are TypeScript source, so Next.js compiles them too.
import type { NextConfig } from "next";
import { PHASE_DEVELOPMENT_SERVER } from "next/constants.js";
import { execSync } from "node:child_process";
import { existsSync, writeFileSync } from "node:fs";

// the repo's one settings file. On Vercel and in the release workflow there is none: they set the values, and a
// value already set always wins.
const env = new URL("../../.env", import.meta.url);
if (existsSync(env)) process.loadEnvFile(env);

const commit = () => { try { return execSync("git rev-parse --short HEAD", { encoding: "utf8" }).trim(); } catch { return "local"; } };

// the security headers every answer carries (CLAUDE.md section 2, Deploying on Vercel: SECURITY HEADERS RULE); the same as the
// other apps', checked by scripts/security-headers.test.ts. The camera reads a table's QR code and the location finds
// places near you, so both stay allowed for this app itself.
const SECURITY = [
  { key: "X-Frame-Options", value: "DENY" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: "camera=(self), geolocation=(self), microphone=(), payment=(), usb=()" },
  { key: "Content-Security-Policy", value: "base-uri 'self'; object-src 'none'; frame-ancestors 'none'" },
];

export default function config(phase: string): NextConfig {
  const dev = phase === PHASE_DEVELOPMENT_SERVER;
  // this build's version, as in the staff app (apps/staff/next.config.ts): given by the release workflow (APP_VERSION),
  // else the git commit it was built from. It goes into the app and into /version.json, which the installed app compares
  // with its own to offer "New version ready" (AppStatus.tsx, CLAUDE.md section 2, Releases and updates). In development
  // no version is set, so nothing is compared.
  const version = dev ? "" : process.env.APP_VERSION || commit();
  if (!dev) writeFileSync(new URL("./public/version.json", import.meta.url), JSON.stringify({ version }) + "\n");
  return {
    transpilePackages: ["@fasolya/ui", "@fasolya/services"],
    images: { unoptimized: true },   // product photos are resized by Supabase Storage, as in the staff app
    env: { NEXT_PUBLIC_APP_VERSION: version },
    // the development copy go.dev.fasolya.com (Vercel's Preview build of the branch dev) is never shown in search: Vercel
    // marks only its own .vercel.app addresses so. Why: its test places would show in Google beside the real ones.
    headers: async () => [{ source: "/:path*", headers: process.env.VERCEL_ENV === "preview"
      ? [...SECURITY, { key: "X-Robots-Tag", value: "noindex, nofollow" }] : SECURITY }],
  };
}
