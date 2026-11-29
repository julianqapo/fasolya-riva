// apps/website/next.config.ts — the product website fasolya.com is built into plain files (output 'export'), like the
// staff app (CLAUDE.md section 2, How each app is served): it has no login, no database and nothing to run on a server.
// Every page is real HTML when it is built, so Google and a link shared on WhatsApp see its words (a plain React app
// would send an empty page and draw it in the browser). The shared design package is TypeScript source, so Next.js
// compiles it too.
import type { NextConfig } from "next";

const config: NextConfig = {
  output: "export",
  transpilePackages: ["@fasolya/ui"],
  images: { unoptimized: true },   // no Next.js image server on plain files
  trailingSlash: true,             // every page is its own folder with an index.html
};

export default config;
