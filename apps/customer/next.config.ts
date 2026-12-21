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
    headers: async () => process.env.VERCEL_ENV === "preview"
      ? [{ source: "/:path*", headers: [{ key: "X-Robots-Tag", value: "noindex, nofollow" }] }] : [],
  };
}
