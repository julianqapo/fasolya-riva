// shop-pc/server/src/main.ts — starts the shop PC's server program: runs the missing migrations (when the owner's database
// login is given), reads the catalog, loads the local key, listens for the database's changes and serves. Part of: the
// local server (CLAUDE.md section 2).
// shortcut: plain http on this computer while developing; the Let's Encrypt certificate for <slug>.local.fasolya.com and
// the emergency page come with pairing (Local address and HTTPS).
import { createServer } from "node:http";
import { readConfig } from "./config.ts";
import { openDatabase } from "./db.ts";
import { loadLocalKey } from "./key.ts";
import { migrate } from "./migrate.ts";
import { readCatalog } from "./schema.ts";
import { createHandler } from "./server.ts";
import { ALLOWED_FUNCTIONS } from "./allowlist.ts";
import { createLive, listen } from "./live.ts";
import { createCloud } from "./cloud.ts";
import { createOrders, keepOrdersLive } from "./orders.ts";

const config = readConfig();
if (config.adminDbUrl) {
  const applied = await migrate(config.adminDbUrl, config.migrationsDir);
  if (applied.length) console.log(`migrations applied: ${applied.join(", ")}`);
}
const db = openDatabase(config.dbUrl);
const catalog = await readCatalog(db.catalog, ALLOWED_FUNCTIONS);
const missing = ALLOWED_FUNCTIONS.filter((f) => !catalog.functions.has(f));
if (missing.length) throw new Error(`the database lacks allow-listed functions: ${missing.join(", ")}`);
const key = loadLocalKey(config.keyFile);

// live updates: the tablets' WebSocket on the same address, fed by one LISTEN connection (live.ts)
const live = createLive({ key });
const listener = listen(config.dbUrl, live);

// app orders in hybrid (orders.ts): read and answered on the cloud with this PC's device token, kept live on the screens,
// and checked against the bills after each reconnection and every 5 minutes (APPROVAL CHECK)
const cloud = config.cloudUrl ? createCloud({ url: config.cloudUrl, key: config.cloudKey, tokenFile: config.cloudTokenFile }) : null;
const orders = cloud ? createOrders({ db, cloud }) : undefined;
const stopOrders = cloud && orders ? keepOrdersLive(cloud, orders, live.deliver) : null;
if (!cloud) console.log("not connected to the cloud (FASOLYA_CLOUD_URL): app orders are not served");

const server = createServer(createHandler({ db, catalog, key, slug: config.slug, type: config.type, appDir: config.appDir, orders }));
server.on("upgrade", (req, socket, head) => live.upgrade(req, socket, head));
server.listen(config.port, () => console.log(`shop PC server for ${config.slug} on port ${config.port}`));
const stop = () => {
  stopOrders?.();
  live.close();
  server.close(() => void Promise.all([listener.close(), db.close()]).then(() => process.exit(0)));
};
process.on("SIGINT", stop);
process.on("SIGTERM", stop);
