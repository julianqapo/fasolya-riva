// apps/staff/next.config.ts — the staff app is built into plain files (CLAUDE.md section 2, How each app is served):
// output 'export', no server features. The shared design and services packages are TypeScript source, so Next.js compiles it too.
import type { NextConfig } from "next";

const config: NextConfig = {
  output: "export",
  transpilePackages: ["@fasolya/ui", "@fasolya/services"],
  images: { unoptimized: true },   // no Next.js image server: product photos are resized by Supabase Storage
  trailingSlash: true,             // every page is its own folder with an index.html, served as plain files
  // while developing, the app is opened as http://<type>.localhost:3100, so the address picks the business type the way
  // <type>.fasolya.com does (sign-up: register_business, 0122); the dev server must accept those addresses
  allowedDevOrigins: ["*.localhost"],
  // `npm run dev:mock` (pretend data, no login needed) runs beside the normal dev server, so it builds in its own folder
  distDir: process.env.FASOLYA_DIST_DIR || ".next",
};

export default config;
