// shared/services/supabase/dev-server.int.ts — for the service tests only (NO DUMMY DATA RULE, CLAUDE.md section 0): the
// real shop PC server, started in this process on the development shop PC database (fasolya_dev, built by
// shop-pc/server/scripts/dev-setup.sh: Riva and Adam with the same ids), and a Supabase client logged in as a real login
// of it. A service under test then runs exactly as the staff app runs on a shop PC (LocalServerAdapter): its reads and
// function calls reach the real tables and functions, never pretend rows. Needs FASOLYA_DEV_DB_URL (the server's login)
// and FASOLYA_DEV_ADMIN_URL (the database owner, to find the owner's staff row); tests are skipped without them.
import { createServer } from "node:http";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { randomUUID } from "node:crypto";
import pg from "pg";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { openDatabase } from "../../../shop-pc/server/src/db.ts";
import { readCatalog } from "../../../shop-pc/server/src/schema.ts";
import { createHandler } from "../../../shop-pc/server/src/server.ts";
import { ALLOWED_FUNCTIONS, CLOUD_ONLY_FUNCTIONS } from "../../../shop-pc/server/src/allowlist.ts";
import { claimsFor } from "../../../cloud/functions/staff-login/login.ts";
import { signJwt } from "../../../shop-pc/server/src/jwt.ts";
import { createPhotoLinks, createPhotoStore } from "../../../shop-pc/server/src/photos.ts";

const DB_URL = process.env.FASOLYA_DEV_DB_URL, ADMIN_URL = process.env.FASOLYA_DEV_ADMIN_URL;
/** The `skip` of every test that needs the development database. */
export const devSkip: string | false = !DB_URL || !ADMIN_URL ? "set FASOLYA_DEV_DB_URL and FASOLYA_DEV_ADMIN_URL (shop-pc/server/scripts/dev-setup.sh)" : false;
const KEY = "test-local-key-".padEnd(48, "x");   // the server's local signing key, made for this run only

export type DevServer = {
  /** The database owner's connection, for reading what was saved and for undoing what a test made. */
  admin: pg.Client;
  /** A client logged in as Riva's (1) or Adam's (2) owner, with the claims the real login gives. */
  owner(idBusiness?: 1 | 2): Promise<SupabaseClient>;
  /** A client logged in as the business's waiter, through the real staff login (password from dev-setup.sh). */
  waiter(slug?: "riva" | "adam"): Promise<SupabaseClient>;
  /** A client logged in through the real staff login with this username and password. */
  login(slug: "riva" | "adam", username: string, password: string): Promise<SupabaseClient>;
  close(): Promise<void>;
};

export async function startDevServer(): Promise<DevServer> {
  const db = openDatabase(DB_URL!);
  const admin = new pg.Client({ connectionString: ADMIN_URL });
  await admin.connect();
  const catalog = await readCatalog(db.catalog, [...ALLOWED_FUNCTIONS, ...CLOUD_ONLY_FUNCTIONS]);
  // product photos of a hybrid business live on the shop PC: this run keeps them in a folder of its own
  const photoDir = mkdtempSync(join(tmpdir(), "fasolya-dev-photos-"));
  const server = createServer(createHandler({ db, catalog, key: KEY, identity: () => ({ slug: "riva", type: "restaurant", ready: true }), appDir: "/nonexistent",
    photos: { store: createPhotoStore(photoDir), links: createPhotoLinks() } }));
  await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
  const base = `http://127.0.0.1:${(server.address() as { port: number }).port}`;
  const client = (token: string) => createClient(base, "shop-pc", { accessToken: async () => token });
  const login = async (slug: "riva" | "adam", username: string, password: string) => {
    const r = await fetch(`${base}/functions/v1/staff-login`, { method: "POST", headers: { "content-type": "application/json" },
      body: JSON.stringify({ slug, username, password }) });
    if (r.status !== 200) throw new Error(`${username} login failed: ${await r.text()}`);
    return client((await r.json()).token);
  };
  return {
    admin,
    async owner(idBusiness = 1) {
      const id = Number((await admin.query("SELECT id FROM public.staff WHERE id_business = $1 AND is_admin", [idBusiness])).rows[0].id);
      return client(await signJwt(claimsFor(idBusiness, id, Math.floor(Date.now() / 1000), randomUUID()), KEY));
    },
    login,
    waiter: (slug = "riva") => login(slug, "waiter", "Waiter#2026"),
    async close() { server.close(); await db.close(); await admin.end(); rmSync(photoDir, { recursive: true, force: true }); },
  };
}
