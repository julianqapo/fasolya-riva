// apps/staff/next.config.ts — the staff app is built into plain files (CLAUDE.md section 2, How each app is served):
// output 'export', no server features. The shared design and services packages are TypeScript source, so Next.js compiles it too.
import type { NextConfig } from "next";
import { PHASE_DEVELOPMENT_SERVER } from "next/constants";
import { execSync } from "node:child_process";
import { existsSync, writeFileSync } from "node:fs";

// the repo's one settings file. On Vercel and in the release workflow there is none: they set the values, and a
// value already set always wins.
const env = new URL("../../.env", import.meta.url);
if (existsSync(env)) process.loadEnvFile(env);

const commit = () => { try { return execSync("git rev-parse --short HEAD", { encoding: "utf8" }).trim(); } catch { return "local"; } };

export default function config(phase: string): NextConfig {
  const dev = phase === PHASE_DEVELOPMENT_SERVER;
  // this build's version: given by the release workflow (APP_VERSION), else the git commit it was built from (the same
  // every time the build loads this file, so the app and the file always agree). It goes into the app and into
  // /version.json, which the running app compares with its own to offer "New version ready" (AppStatus.tsx). In
  // development no version is set, so nothing is compared.
  const version = dev ? "" : process.env.APP_VERSION || commit();
  if (!dev) writeFileSync(new URL("./public/version.json", import.meta.url), JSON.stringify({ version }) + "\n");
  return {
    ...(dev ? {} : { output: "export" }),
    transpilePackages: ["@fasolya/ui", "@fasolya/services"],
    images: { unoptimized: true },   // no Next.js image server: product photos are resized by Supabase Storage
    trailingSlash: true,             // every page is its own folder with an index.html, served as plain files
    // while developing, the app is opened as http://<type>.localhost:3100, so the address picks the business type the way
    // <type>.fasolya.com does (sign-up: register_business, 0122); the dev server must accept those addresses
    allowedDevOrigins: ["*.localhost"],
    env: { NEXT_PUBLIC_APP_VERSION: version },
    // while developing, <type>.localhost:3100 gets public/types/<type>/ the way <type>.fasolya.com does
    // (vercel.json), and plain localhost:3100 falls back to public/brand/ (like shop-pc/server/src/tablets/static.ts);
    // the built files have no rewrites, Vercel and the shop's server choose there
    ...(dev ? { rewrites: async () => [
      { source: "/:file(manifest.webmanifest|apple-touch-icon.png|icon.svg|badge.png|favicon.ico)",
        has: [{ type: "host" as const, value: "(?<type>[a-z]+)\\.localhost" }], destination: "/types/:type/:file" },
      { source: "/:file(manifest.webmanifest|apple-touch-icon.png|icon.svg|badge.png|favicon.ico)",
        destination: "/brand/:file" },
    ] } : {}),
  };
}
