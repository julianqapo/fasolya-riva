// apps/staff/app/vercel-config.test.ts — apps/staff/vercel.json holds only keys Vercel accepts (CLAUDE.md section 2,
// Deploying on Vercel). Why: JSON has no comments, and the file's header note was once written as a "$comment" key;
// Vercel refused every build of the staff app with "should NOT have additional property `$comment`". The file's
// explanation lives in docs/staff/business-types/restaurant.md instead.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

// Vercel's top-level settings (https://openapi.vercel.sh/vercel.json); a new one is added here when the file needs it
const ALLOWED = ["$schema", "buildCommand", "cleanUrls", "crons", "devCommand", "framework", "functions", "headers",
  "ignoreCommand", "images", "installCommand", "outputDirectory", "public", "redirects", "regions", "rewrites", "trailingSlash"];

test("apps/staff/vercel.json has only keys Vercel accepts", () => {
  const config = JSON.parse(readFileSync(new URL("../vercel.json", import.meta.url), "utf8"));
  for (const key of Object.keys(config)) assert.ok(ALLOWED.includes(key), `vercel.json: Vercel refuses the key "${key}"`);
});
