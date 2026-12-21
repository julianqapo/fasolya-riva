// shop-pc/server/src/tablets/static.ts — hands out the staff app's built files on the shop's network (CLAUDE.md section 2, How each
// app is served: the same plain files as on <type>.fasolya.com). Every page is a folder with an index.html (trailingSlash),
// so /bill/?id=4 is bill/index.html. The PWA manifest and the icons come from the business type's own folder
// (public/types/<type>/), as Vercel does by address: without them the tab and every page's logo would be empty. A PC that
// does not know its business yet (before the owner's approval), or a type whose folder is not built yet, gets the neutral
// Fasolya ones (public/brand/). Why: it showed the restaurant's icons and name to every PC, a hotel's or a clinic's too.
import { createReadStream, statSync } from "node:fs";
import { extname, join, normalize, sep } from "node:path";
import { pipeline } from "node:stream";
import type { IncomingMessage, ServerResponse } from "node:http";
import { failed } from "./guard.ts";

const TYPES: Record<string, string> = {
  ".html": "text/html; charset=utf-8", ".js": "text/javascript; charset=utf-8", ".css": "text/css; charset=utf-8",
  ".json": "application/json", ".txt": "text/plain; charset=utf-8", ".svg": "image/svg+xml", ".png": "image/png",
  ".ico": "image/x-icon", ".webp": "image/webp", ".woff2": "font/woff2", ".webmanifest": "application/manifest+json",
  // the barcode reader of the New invoice window (zxing_reader.wasm): a browser compiles it only when served as wasm
  ".wasm": "application/wasm",
};
/** The security headers every file of the app carries, the same as on <type>.fasolya.com (apps/staff/vercel.json; CLAUDE.md
 *  section 2, SECURITY HEADERS RULE), checked by scripts/security-headers.test.ts. None of them needs https, so the emergency
 *  page (plain http) works the same. */
export const SECURITY: Record<string, string> = {
  "X-Frame-Options": "DENY",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "strict-origin-when-cross-origin",
  "Permissions-Policy": "camera=(self), geolocation=(self), microphone=(), payment=(), usb=()",
  "Content-Security-Policy": "base-uri 'self'; object-src 'none'; frame-ancestors 'none'",
};
const TYPE_FILES = new Set(["/manifest.webmanifest", "/icon.svg", "/apple-touch-icon.png", "/badge.png", "/favicon.ico"]);

/** The file a path asks for inside the app folder, or null; never a path outside it ("/../" is refused). The manifest and
 *  icons are the type's (null: not known yet), else the neutral ones. */
export function resolveAppFile(appDir: string, type: string | null, pathname: string): string | null {
  let path: string;
  try { path = decodeURIComponent(pathname); } catch { return null; }
  if (path.includes("\0") || !path.startsWith("/")) return null;
  if (TYPE_FILES.has(path)) {
    const own = type && /^[a-z]+$/.test(type) ? resolveAppFile(appDir, null, `/types/${type}${path}`) : null;   // a type name is letters only
    return own ?? resolveAppFile(appDir, null, `/brand${path}`);
  }
  const root = normalize(appDir + sep);
  const file = normalize(join(root, path.endsWith("/") ? path + "index.html" : path));
  if (!file.startsWith(root)) return null;
  try {
    const st = statSync(file);
    if (st.isFile()) return file;
    if (st.isDirectory()) { const index = join(file, "index.html"); return statSync(index).isFile() ? index : null; }
  } catch { /* not there */ }
  return null;
}

export function serveApp(appDir: string, type: string | null, req: IncomingMessage, res: ServerResponse, pathname: string) {
  const file = resolveAppFile(appDir, type, pathname);
  const notFound = file === null;
  const send = file ?? resolveAppFile(appDir, type, "/404.html");
  if (!send) { res.writeHead(404, { ...SECURITY, "Content-Type": "text/plain; charset=utf-8" }).end("Not found"); return; }
  const headers: Record<string, string> = {
    "Content-Type": TYPES[extname(send)] ?? "application/octet-stream",
    // the build's own files never change (their names carry a hash); pages and version.json must be fetched fresh,
    // so "New version ready" is seen (CLAUDE.md section 2, Releases and updates)
    "Cache-Control": pathname.startsWith("/_next/static/") ? "public, max-age=31536000, immutable" : "no-cache",
    ...SECURITY,
  };
  res.writeHead(notFound ? 404 : 200, headers);
  if (req.method === "HEAD") { res.end(); return; }
  // a file that cannot be read now (an update replacing it, a broken disk) cuts off this one answer, and a tablet gone
  // halfway lets the file go; with pipe() the first ended the whole program. Only the first is told to the developer
  pipeline(createReadStream(send), res, (e) => { if (e && !/^(ECONNRESET|EPIPE|ERR_STREAM_|ECANCELED)/.test(e.code ?? "")) failed("reading a file of the app", e); });
}
