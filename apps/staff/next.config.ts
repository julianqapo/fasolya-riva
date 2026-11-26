// apps/staff/next.config.ts — the staff app is built into plain files (CLAUDE.md section 2, How each app is served):
// output 'export', no server features. The shared design and services packages are TypeScript source, so Next.js compiles it too.
import type { NextConfig } from "next";

const config: NextConfig = {
  output: "export",
  transpilePackages: ["@fasolya/ui", "@fasolya/services"],
  images: { unoptimized: true },   // no Next.js image server: product photos are resized by Supabase Storage
  trailingSlash: true,             // every page is its own folder with an index.html, served as plain files
};

export default config;
