// scripts/release/deploy-functions.ts — uploads every cloud function in cloud/functions/ to a Supabase project (CLAUDE.md
// section 2, Releases and updates): run by the release workflow right after that project's migrations, first on the
// development project, then on production; and on the development project by every push to main that changes a function
// or a migration (.github/workflows/dev-database.yml, when its "dev" environment holds SUPABASE_ACCESS_TOKEN). Why: the cloud runs its own uploaded copy of each function, and a push to main
// never changes it; uploaded by hand, a fixed function stayed old on the cloud. Example: staff-login kept refusing
// restaurant.localhost after its fix was committed, because nobody uploaded it.
// Each function is sent with every file it imports, also from another function's folder (customer-signup uses
// customer-api/api.ts), named from cloud/functions/, through Supabase's Management API.
// Usage: node scripts/release/deploy-functions.ts <dev|production>   (SUPABASE_ACCESS_TOKEN; production: FASOLYA_PROD_PROJECT_REF)
// Going back a version never takes a function back: like a migration, a bad function is fixed forward in a new release.
import { readFileSync, readdirSync, statSync } from "node:fs";
import { dirname, join, normalize } from "node:path";
import { fileURLToPath } from "node:url";

const DEV_REF = "ujnhhywkyiucczmmgtto";   // the development project, confirmed by the owner (2026-11-22)
export const FUNCTIONS_DIR = fileURLToPath(new URL("../../cloud/functions", import.meta.url));

/** Every function and whether Supabase checks the caller's login before it runs (cloud/functions/README.md says why for
 *  each). A function folder missing here fails deploy-functions.test.ts, so a new one is never left off the release. */
export const FUNCTIONS: Record<string, { verifyJwt: boolean }> = {
  "staff-login": { verifyJwt: false },       // how a person without a login gets one
  "customer-api": { verifyJwt: true },
  "customer-signup": { verifyJwt: false },   // how a person without a login gets one
  "push-sender": { verifyJwt: false },       // its own key guards it
  "shop-pc-dns": { verifyJwt: true },
  "payment-gateway": { verifyJwt: true },   // the owner's own login, checked again by the database
  "payment-sweep": { verifyJwt: false },     // its own key guards it (pg_cron wakes it, with no login)
  "admin-alert-sender": { verifyJwt: false },   // its own key guards it (pg_cron wakes it, with no login)
};

/** The function folders in cloud/functions/ (each has an index.ts). */
export function functionFolders(dir = FUNCTIONS_DIR): string[] {
  return readdirSync(dir).filter((n) => statSync(join(dir, n)).isDirectory()).sort();
}

/** The files a function needs: its index.ts and every file it imports with a relative path, followed through, named from
 *  cloud/functions/ (e.g. "customer-api/api.ts"). A relative import that leaves cloud/functions/ is refused. */
export function filesFor(name: string, dir = FUNCTIONS_DIR): string[] {
  const seen = new Set<string>();
  const visit = (rel: string) => {
    if (seen.has(rel)) return;
    if (rel.startsWith("..")) throw new Error(`${name}: imports ${rel}, outside cloud/functions/`);
    seen.add(rel);
    const text = readFileSync(join(dir, rel), "utf8");
    for (const m of text.matchAll(/(?:from|import)\s*\(?\s*["'](\.{1,2}\/[^"']+)["']/g)) {
      visit(normalize(join(dirname(rel), m[1])));
    }
  };
  visit(`${name}/index.ts`);
  return [...seen].sort();
}

/** The upload Supabase's Management API takes (POST /v1/projects/<ref>/functions/deploy?slug=<name>): the metadata,
 *  then each file named by its path, so "../customer-api/api.ts" resolves as it does here. */
export function uploadFor(name: string, dir = FUNCTIONS_DIR): FormData {
  const conf = FUNCTIONS[name];
  if (!conf) throw new Error(`${name}: not in FUNCTIONS (scripts/release/deploy-functions.ts)`);
  const form = new FormData();
  form.append("metadata", JSON.stringify({ name, entrypoint_path: `${name}/index.ts`, verify_jwt: conf.verifyJwt }));
  for (const f of filesFor(name, dir)) form.append("file", new Blob([readFileSync(join(dir, f))], { type: "application/typescript" }), f);
  return form;
}

/** Uploads every function to the project; stops at the first one Supabase refuses, naming it and its answer. */
export async function deployAll(ref: string, token: string, dir = FUNCTIONS_DIR): Promise<string[]> {
  const done: string[] = [];
  for (const name of functionFolders(dir)) {
    const res = await fetch(`https://api.supabase.com/v1/projects/${ref}/functions/deploy?slug=${encodeURIComponent(name)}`, {
      method: "POST", headers: { Authorization: `Bearer ${token}` }, body: uploadFor(name, dir),
    });
    if (!res.ok) throw new Error(`${name}: Supabase answered ${res.status} ${(await res.text()).slice(0, 300)}`);
    done.push(name);
  }
  return done;
}

if (process.argv[1]?.endsWith("deploy-functions.ts")) {
  const which = process.argv[2];
  const token = process.env.SUPABASE_ACCESS_TOKEN;
  const ref = which === "dev" ? DEV_REF : which === "production" ? process.env.FASOLYA_PROD_PROJECT_REF : undefined;
  if (which === "production" && !ref) { console.log("No production project yet (before launch): skipped."); process.exit(0); }
  if (!ref || !token) { console.error("usage: node scripts/release/deploy-functions.ts <dev|production>, with SUPABASE_ACCESS_TOKEN set"); process.exit(2); }
  if (which === "production" && ref === DEV_REF) { console.error("refusing: FASOLYA_PROD_PROJECT_REF is the development project"); process.exit(2); }
  deployAll(ref, token).then((d) => console.log(`${which}: uploaded ${d.join(", ")}`), (e) => { console.error((e as Error).message); process.exit(1); });
}
