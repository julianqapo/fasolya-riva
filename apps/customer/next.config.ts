// apps/customer/next.config.ts — the customer app runs as a normal Next.js server on the cloud only (CLAUDE.md section 2,
// How each app is served): its business pages (go.fasolya.com/riva) cannot be built ahead of time, since businesses sign
// up every day. The shared design and services packages are TypeScript source, so Next.js compiles them too.
import type { NextConfig } from "next";

const config: NextConfig = {
  transpilePackages: ["@fasolya/ui", "@fasolya/services"],
  images: { unoptimized: true },   // product photos are resized by Supabase Storage, as in the staff app
};

export default config;
