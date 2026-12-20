// apps/admin/next.config.ts — the admin app is built into plain files, like the staff app (CLAUDE.md section 2, How each app
// is served): output 'export', no server features. Why plain files: it only reads and calls the cloud's admin functions from
// the browser, so a server would be one more thing to run and secure. The shared packages are TypeScript source, so Next.js
// compiles them too.
import type { NextConfig } from "next";
import { PHASE_DEVELOPMENT_SERVER } from "next/constants";
import { execSync } from "node:child_process";
import { existsSync, writeFileSync } from "node:fs";

// the repo's one settings file; on Vercel there is none and its own values are used
const env = new URL("../../.env", import.meta.url);
if (existsSync(env)) process.loadEnvFile(env);

const commit = () => { try { return execSync("git rev-parse --short HEAD", { encoding: "utf8" }).trim(); } catch { return "local"; } };

export default function config(phase: string): NextConfig {
  const dev = phase === PHASE_DEVELOPMENT_SERVER;
  // this build's version, for "New version ready" (AppStatus.tsx), as in the staff app; none while developing
  const version = dev ? "" : process.env.APP_VERSION || commit();
  if (!dev) writeFileSync(new URL("./public/version.json", import.meta.url), JSON.stringify({ version }) + "\n");
  return {
    output: "export",
    transpilePackages: ["@fasolya/ui", "@fasolya/services"],
    images: { unoptimized: true },
    trailingSlash: true,   // every page is its own folder with an index.html, served as plain files
    // while developing, the app is opened as http://admin.localhost:3500, as admin.fasolya.com is in production
    allowedDevOrigins: ["*.localhost"],
    env: { NEXT_PUBLIC_APP_VERSION: version },
  };
}
