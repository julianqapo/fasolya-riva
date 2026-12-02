// shop-pc/server/src/main.ts — starts the shop PC's server program: runs the missing migrations (when the owner's database
// login is given), reads the catalog, loads the local key, listens for the database's changes and serves. Part of: the
// local server (CLAUDE.md section 2).
// A new PC starts unpaired and shows its setup page; pairing, the first copy of the business and the sync worker follow
// (lifecycle.ts).
// shortcut: plain http; the Let's Encrypt certificate for <slug>.local.fasolya.com and the emergency page come next
// (README, Not built yet).
import { createServer } from "node:http";
import { join } from "node:path";
import { readConfig } from "./config.ts";
import { openDatabase } from "./db.ts";
import { loadLocalKey } from "./key.ts";
import { migrate } from "./migrate.ts";
import { readCatalog } from "./schema.ts";
import { createHandler, type Identity } from "./server.ts";
import { ALLOWED_FUNCTIONS } from "./allowlist.ts";
import { createLive, listen } from "./live.ts";
import { createCloudVerifier } from "./jwt.ts";
import { createCloud } from "./cloud.ts";
import { createOrders, keepOrdersLive } from "./orders.ts";
import { createPushRelay } from "./push.ts";
import { keepBillRequests } from "./bill-requests.ts";
import { createPairing } from "./pairing.ts";
import { startLifecycle, type Lifecycle } from "./lifecycle.ts";
import { findPrinters, type FoundPrinter } from "./printers.ts";
import { startHttps, lanAddress, type Https } from "./https.ts";
import { startEmergency, type Emergency } from "./emergency.ts";
import { createPhotoLinks, createPhotoStore } from "./photos.ts";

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

// live updates: the tablets' WebSocket on the same address, fed by one LISTEN connection (live.ts); the same wake-up tells
// the sync worker a change was queued
let lifecycle: Lifecycle | null = null;
// cloud mode: staff log in through the cloud, so the PC also checks the cloud's own logins (its public keys, every hour)
const cloudVerifier = config.cloudUrl ? createCloudVerifier(config.cloudUrl) : null;
if (cloudVerifier) {
  const refresh = () => void cloudVerifier.refresh().catch(() => undefined);
  refresh();
  setInterval(refresh, 3_600_000).unref();
}
const live = createLive({ key, verify: cloudVerifier ? (t, n) => cloudVerifier.verify(t, n) : undefined });
const listener = listen(config.dbUrl, live, () => lifecycle?.wake());

// the cloud: app orders with this PC's device token (orders.ts), its changes with its sync token (sync.ts)
const cloud = config.cloudUrl ? createCloud({ url: config.cloudUrl, key: config.cloudKey, tokenFile: config.cloudTokenFile }) : null;
const syncCloud = config.cloudUrl ? createCloud({ url: config.cloudUrl, key: config.cloudKey, tokenFile: join(config.dataDir, "sync-token") }) : null;
const orders = cloud ? createOrders({ db, cloud, keptFile: join(config.dataDir, "kept-orders.json") }) : undefined;
// a hybrid tablet's push sign-up, passed on for the staff member this PC checked (push.ts)
const push = cloud ? createPushRelay({ db, cloud }) : undefined;
let stopOrders: (() => void) | null = null;

// a hybrid business's product photos, in the PC's own folder (photos.ts, IMAGE SYNC RULE)
const photoStore = createPhotoStore(join(config.dataDir, "photos"));
const photos = { store: photoStore, links: createPhotoLinks() };

// pairing, the first copy and the sync worker, one after the other (lifecycle.ts); a PC set up by hand skips them
const pairing = config.slug ? null : createPairing({ dataDir: config.dataDir, cloudUrl: config.cloudUrl, cloudKey: config.cloudKey });
if (pairing && cloud && syncCloud) {
  lifecycle = startLifecycle({ db, dbUrl: config.dbUrl, adminUrl: config.adminDbUrl, migrationsDir: config.migrationsDir, pairing, cloud, syncCloud,
    printWidth: config.printWidth, photos: photoStore, onCloudChange: (c) => live.deliver(c),
    onReady: () => { if (!stopOrders && orders) stopOrders = keepHybridWork(); } });
  console.log(`this PC's setup page: http://localhost:${config.port}/setup/`);
} else if (cloud && orders) {
  stopOrders = keepHybridWork();
}
/** What a hybrid PC at work keeps in step with the cloud: the waiting app orders (orders.ts) and the customers' "Ask for
 *  the bill" (bill-requests.ts). */
function keepHybridWork() {
  const stopOrderWatch = keepOrdersLive(cloud!, orders!, live.deliver);
  const asks = keepBillRequests({ db, cloud: cloud! });
  return () => { stopOrderWatch(); asks.stop(); };
}
const identity = (): Identity => {
  if (!pairing) return { slug: config.slug, type: config.type, ready: true };
  const s = pairing.state();
  // cloud mode with a shop PC: ready as soon as it is approved; every request is passed on to the cloud (proxy.ts)
  if (lifecycle?.mode() === "cloud") return { slug: s.slug, type: s.type, ready: true, mode: "cloud" };
  // a switched-off PC (replaced) still takes logins and serves the app, so staff can read what never reached the cloud
  // (the UNSENT CHANGES screen, list_unsent_changes); the database refuses every save there (SERVER_REPLACED)
  return { slug: s.paired ? s.slug : null, type: s.type, ready: pairing.stage() === "ready" || (pairing.stage() === "replaced" && s.local_ready) };
};

// the printers this PC reaches, for the Printers page: looked for again when asked a minute after the last look
let found: { at: number; list: Promise<FoundPrinter[]> } | null = null;
const printers = { found: () => {
  if (!found || Date.now() - found.at > 60_000) found = { at: Date.now(), list: findPrinters(config.extraPrinters).catch(() => []) };
  return found.list;
} };
let emergency: Emergency | null = null;
const handlerDeps = { db, catalog, key, identity, appDir: config.appDir, orders, setup: lifecycle ?? undefined, printers, photos, push,
  cloud: cloudVerifier ? { url: config.cloudUrl, key: config.cloudKey, verify: (t: string, n: number) => cloudVerifier.verify(t, n) } : undefined,
  emergency: () => emergency?.status() ?? null };
const handler = createHandler(handlerDeps);
const server = createServer(handler);
server.on("upgrade", (req, socket, head) => live.upgrade(req, socket, head));
server.listen(config.port, () => console.log(`shop PC server on port ${config.port}`));

// emergency mode (emergency.ts): only a hybrid PC at work announces itself and keeps the plain door; the door's handler
// takes only its own logins, and only while it is open. Off with FASOLYA_EMERGENCY_PORT=0 (developing).
if (pairing && config.emergencyPort > 0) {
  const doorHandler = createHandler({ ...handlerDeps, door: { open: () => emergency?.open() ?? false } });
  const startWhenWorking = () => {
    const id = pairing.identity(), s = pairing.state();
    const working = !!id && s.local_ready && !s.replaced && s.sync_type === "hybrid" && lifecycle?.mode() === "local";
    if (working && !emergency) emergency = startEmergency({ slug: id.slug, port: config.emergencyPort, address: () => lanAddress(),
      handler: doorHandler, upgrade: (req, socket, head) => live.upgrade(req, socket, head) });
    if (!working && emergency) { void emergency.stop(); emergency = null; }
  };
  startWhenWorking();
  setInterval(startWhenWorking, 60_000).unref();
}

// the secure address <slug>.local.fasolya.com (https.ts): once the PC is paired and knows its name; off with
// FASOLYA_HTTPS_PORT=0 (developing). A PC switched off keeps it: staff still read what never reached the cloud there.
let https: Https | null = null;
if (pairing && cloud && config.httpsPort > 0) {
  const startWhenNamed = () => {
    const id = pairing.identity();
    if (https || !id) return;
    https = startHttps({ dataDir: config.dataDir, slug: id.slug, port: config.httpsPort, handler, upgrade: (req, socket, head) => live.upgrade(req, socket, head),
      dns: (body) => cloud.fn("shop-pc-dns", body), staging: config.acmeStaging });
  };
  startWhenNamed();
  setInterval(startWhenNamed, 60_000).unref();
}
const stop = () => {
  stopOrders?.();
  live.close();
  void lifecycle?.stop();
  server.close(() => void Promise.all([listener.close(), db.close()]).then(() => process.exit(0)));
};
process.on("SIGINT", stop);
process.on("SIGTERM", stop);
