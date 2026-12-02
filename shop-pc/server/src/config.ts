// shop-pc/server/src/config.ts — what the shop PC's server program needs to start, read from its environment (the
// installer writes it; while developing, scripts/dev-setup.sh prints it). Part of: the local server (CLAUDE.md section 2,
// Local server jobs). Nothing here is a secret except the database password inside FASOLYA_DB_URL; the local key lives in
// its own file (key.ts).
import { fileURLToPath } from "node:url";
import { join } from "node:path";

export type Config = {
  /** The server's own database login (fasolya_server: setup.ts). Every request runs as a login role inside it. */
  dbUrl: string;
  /** The database owner's login, used only to run migrations at start; empty = migrations are not run. */
  adminDbUrl: string;
  port: number;
  /** The business this PC serves (one per server, BUSINESS ISOLATION RULE) and its type (which PWA manifest and icons it
   *  hands out). Normally empty: pairing learns them from the cloud (pairing.ts). Set by hand only for a PC that is not
   *  paired with a cloud (developing with the made-up businesses of scripts/dev-setup.sh). */
  slug: string;
  type: string;
  /** The PC's own files: the local key, its id and pairing, its cloud logins (never in the repo). */
  dataDir: string;
  /** The staff app's built files (apps/staff/out, from `npm run build:staff`). */
  appDir: string;
  /** The file holding the local key that signs staff logins (TOKEN SIGNING RULE, THE LOCAL KEY). */
  keyFile: string;
  /** sql/migrations: run at start, the ones for this server only (SCHEMA DEPLOYMENT RULE). */
  migrationsDir: string;
  /** The cloud (the Supabase project's address and its publishable key, which every app holds) and the file with this
   *  PC's device token (cloud.ts). Empty address: the PC is not connected to the cloud; app orders answer CLOUD_NOT_PAIRED. */
  cloudUrl: string;
  cloudKey: string;
  cloudTokenFile: string;
  /** Printers the network scan cannot see (another network or port): "10.0.5.20,10.0.5.21:9101" (printers.ts). */
  extraPrinters: string[];
  /** The tickets' width in dots: 576 for 80 mm paper (the default), 384 for 58 mm. */
  printWidth: number;
  /** The secure address's port (https.ts): 443 on a shop PC; 0 turns it off (developing: no certificate is asked for). */
  httpsPort: number;
  /** Let's Encrypt's test service instead of the real one (FASOLYA_ACME=staging), to try the certificate steps. */
  acmeStaging: boolean;
  /** Emergency mode's plain door (emergency.ts): port 80 on a shop PC; 0 turns emergency mode off (developing). */
  emergencyPort: number;
  /** Set by the launcher on an installed PC (shop-pc/installer/run.mjs): where Node, the launcher and the release key are,
   *  this version's number, and where new versions are published (updates.ts). Empty while developing: no updates. */
  installDir: string;
  version: string;
  releasesUrl: string;
};

const repoRoot = fileURLToPath(new URL("../../../", import.meta.url));

/** Reads the settings; a missing one stops the start with its name, never a guess. */
export function readConfig(env: Record<string, string | undefined> = process.env): Config {
  const need = (name: string) => {
    const v = env[name]?.trim();
    if (!v) throw new Error(`${name} is not set (see shop-pc/server/README.md)`);
    return v;
  };
  const slug = (env.FASOLYA_SLUG ?? "").trim().toLowerCase();
  const type = (env.FASOLYA_TYPE ?? "").trim().toLowerCase();
  if (slug && !/^[a-z0-9-]{3,40}$/.test(slug)) throw new Error("FASOLYA_SLUG is not a link name (SLUG RULE)");
  if (type && !/^[a-z]+$/.test(type)) throw new Error("FASOLYA_TYPE is not a business type name");
  if (!slug !== !type) throw new Error("FASOLYA_SLUG and FASOLYA_TYPE go together (a PC set up by hand), or neither (paired)");
  if (!slug && !env.FASOLYA_CLOUD_URL?.trim()) throw new Error("set FASOLYA_CLOUD_URL to pair this PC, or FASOLYA_SLUG and FASOLYA_TYPE to run it by hand");
  if (!slug && !env.FASOLYA_ADMIN_DB_URL?.trim()) throw new Error("FASOLYA_ADMIN_DB_URL is needed to copy the business at pairing");
  const dataDir = env.FASOLYA_DATA_DIR?.trim() || join(repoRoot, "shop-pc/server/.data");
  const port = Number(env.FASOLYA_PORT ?? 3400);
  if (env.FASOLYA_CLOUD_URL?.trim() && !env.FASOLYA_CLOUD_KEY?.trim()) throw new Error("FASOLYA_CLOUD_KEY is not set (see shop-pc/server/README.md)");
  if (!Number.isInteger(port) || port < 1 || port > 65535) throw new Error("FASOLYA_PORT is not a port number");
  return {
    dbUrl: need("FASOLYA_DB_URL"),
    adminDbUrl: env.FASOLYA_ADMIN_DB_URL?.trim() ?? "",
    port, slug, type,
    appDir: env.FASOLYA_APP_DIR?.trim() || join(repoRoot, "apps/staff/out"),
    dataDir,
    keyFile: env.FASOLYA_KEY_FILE?.trim() || join(dataDir, "local-key"),
    extraPrinters: (env.FASOLYA_PRINTERS ?? "").split(",").map((x) => x.trim()).filter(Boolean),
    printWidth: env.FASOLYA_PRINT_WIDTH?.trim() === "384" ? 384 : 576,
    httpsPort: Number(env.FASOLYA_HTTPS_PORT ?? 443),
    acmeStaging: env.FASOLYA_ACME?.trim() === "staging",
    emergencyPort: Number(env.FASOLYA_EMERGENCY_PORT ?? 80),
    migrationsDir: env.FASOLYA_MIGRATIONS_DIR?.trim() || join(repoRoot, "sql/migrations"),
    cloudUrl: env.FASOLYA_CLOUD_URL?.trim() ?? "",
    cloudKey: env.FASOLYA_CLOUD_KEY?.trim() ?? "",
    cloudTokenFile: env.FASOLYA_CLOUD_TOKEN_FILE?.trim() || join(dataDir, "cloud-token"),
    installDir: env.FASOLYA_INSTALL_DIR?.trim() ?? "",
    version: env.FASOLYA_VERSION?.trim() ?? "",
    // the 'releases' bucket of the cloud this PC belongs to (public to read; the release workflow writes it)
    releasesUrl: env.FASOLYA_RELEASES_URL?.trim()
      || (env.FASOLYA_CLOUD_URL?.trim() ? `${env.FASOLYA_CLOUD_URL.trim().replace(/\/+$/, "")}/storage/v1/object/public/releases` : ""),
  };
}
