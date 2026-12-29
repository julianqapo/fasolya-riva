// shop-pc/server/src/main.ts — starts the shop PC's server program: runs the missing migrations (when the owner's database
// login is given), reads the catalog, loads the local key, listens for the database's changes and serves. Part of: the
// local server (CLAUDE.md section 2).
// A new PC starts unpaired and shows its setup page; pairing, the first copy of the business and the sync worker follow
// (lifecycle.ts).
// It serves on its plain port (the shop's own tools and the setup page), on <slug>.local.fasolya.com with its real
// certificate once paired (https.ts), and, for a hybrid PC at work, on the emergency door (emergency.ts).
import { createServer } from "node:http";
import { join } from "node:path";
import { keepAwake, runCommand } from "./computer/awake.ts";
import { autoTime, startClock } from "./computer/clock.ts";
import { readConfig } from "./start/config.ts";
import { openClient, openDatabase } from "./database/db.ts";
import { dropLeftovers } from "./start/fresh.ts";
import { createBusinessZone } from "./printing/zone.ts";
import { loadLocalKey } from "./tablets/key.ts";
import { migrate } from "./database/migrate.ts";
import { readCatalog } from "./database/schema.ts";
import { createHandler, type Identity } from "./tablets/server.ts";
import { createStaffNow } from "./tablets/staff-now.ts";
import { createLive, listen } from "./tablets/live.ts";
import { createCloudVerifier } from "./tablets/jwt.ts";
import { createCloud, createCloudReauth } from "./cloud/cloud.ts";
import { createOrders, keepOrdersLive } from "./cloud/orders.ts";
import { createPushRelay } from "./cloud/push.ts";
import { createDebtRelay } from "./cloud/debts.ts";
import { createHistoryRelay } from "./cloud/history.ts";
import { keepBillRequests } from "./cloud/bill-requests.ts";
import { keepOnlinePayments } from "./cloud/online-payments.ts";
import { createPairing, ownDatabase } from "./start/pairing.ts";
import { startLifecycle, type Lifecycle } from "./start/lifecycle.ts";
import { createPrinters } from "./printing/printers.ts";
import { startHttps, type Https } from "./network/https.ts";
import { logCertificateNotRenewed, logClockDrift, logDatabaseRestarted, logPortBusy, logProgramError } from "./cloud/errorlog.ts";
import { cutUnread, dropRequest, dropSocket, failed, guarded, reportTo } from "./tablets/guard.ts";
import { keepPort } from "./network/port.ts";
import { createNetwork } from "./network/network.ts";
import { startEmergency, type Emergency } from "./network/emergency.ts";
import { createPhotoStore } from "./cloud/photos.ts";
import { markWorks, startUpdates } from "./updates/updates.ts";
import { runtimeOf, runtimeRoot, thisPlatform, type Platform } from "./updates/releases.ts";
import { postgresFailed, usePostgres } from "./database/postgres-windows.ts";
import { watchDatabase } from "./database/database-watch.ts";
import { PG_SERVICE } from "../../installer/run.mjs";
import { spawnSync } from "node:child_process";
import { readFileSync, rmSync, writeFileSync } from "node:fs";

/** The launcher's "start the next version" code (shop-pc/installer/run.mjs); with no next version, the same one at once. */
const SWAP = 75;
const config = readConfig();
const installed = !!(config.installDir && config.version);
const runtimeDir = installed ? runtimeRoot(config.installDir, config.dataDir) : "";
if (installed) { void keepAwake(); void autoTime(); }   // only a shop's PC, never a developer's (awake.ts, clock.ts)

/** Waits until the database answers, at most `seconds`. Why: a database still starting (the computer just switched on,
 *  PostgreSQL restarting for its fixes) is not a broken version, and the launcher goes back from a new version
 *  that stops before it said it works (run.mjs). */
async function answers(url: string, seconds: number) {
  for (let i = 0; ; i++) {
    const c = openClient(url);
    try { await c.connect(); await c.end(); return; }
    catch (e) { await c.end().catch(() => undefined); if (i >= seconds) throw e; await new Promise((r) => setTimeout(r, 1000)); }
  }
}

// Windows: PostgreSQL's program files follow the version (postgres-windows.ts), before anything uses the database
if (process.platform === "win32" && installed && config.adminDbUrl) {
  await usePostgres({ want: runtimeOf(join(config.dataDir, "versions", config.version)).postgres, installDir: config.installDir,
    dataDir: config.dataDir, runtimeDir, ready: () => answers(config.adminDbUrl, 90),
    run: (cmd, args, verbatim) => {
      const r = spawnSync(cmd, args, { encoding: "utf8", windowsVerbatimArguments: verbatim, stdio: ["ignore", "pipe", "pipe"], timeout: 120_000 });
      if (r.status !== 0) throw new Error(`${cmd} ${args[0]}: ${(r.stderr || r.stdout || r.error?.message || "").trim()}`);
      return r.stdout;
    } });
}
// Windows: started again whenever it stops (database-watch.ts), also while the program below still waits for it
let logRestart: ((at: Date) => Promise<boolean>) | null = null;
const databaseWatch = process.platform === "win32" && installed && config.adminDbUrl
  ? watchDatabase({ answers: () => answers(config.adminDbUrl, 0), start: () => runCommand("sc.exe", ["start", PG_SERVICE]),
    warn: async (at) => await logRestart?.(at) ?? false })
  : null;
if (config.adminDbUrl) {
  await answers(config.adminDbUrl, 180).catch(() => undefined);
  // the old copy a "Start again on this PC" could not delete, e.g. the power went out (fresh.ts)
  await dropLeftovers(config.adminDbUrl).catch((e) => console.error("the old database is not deleted yet:", (e as Error).message));
  try {
    const applied = await migrate(config.adminDbUrl, config.migrationsDir);
    if (applied.length) console.log(`migrations applied: ${applied.join(", ")}`);
  } catch (e) {
    // the failed migration was rolled back; the launcher goes back to the version before (run.mjs), and the developer
    // hears it (SCHEMA DEPLOYMENT RULE: MIGRATION_FAILED, critical)
    await reportMigrationFailed(config.adminDbUrl, config.version, e as Error).catch(() => undefined);
    throw e;
  }
}

/** MIGRATION_FAILED in the developer's error log, in a transaction of its own (the migration's own was undone). */
async function reportMigrationFailed(adminUrl: string, version: string, e: Error) {
  const c = openClient(adminUrl);
  await c.connect();
  try {
    await c.query(`SELECT public.log_system_error(COALESCE((SELECT id FROM public.business ORDER BY id LIMIT 1), 0), 'sync', 'MIGRATION_FAILED',
      $1, $2::jsonb, 'critical')`, [e.message.slice(0, 500), JSON.stringify({ version })]);
  } finally { await c.end(); }
}
const db = openDatabase(config.dbUrl, () => loginNow());   // asked later: the clock starts below
const catalog = await readCatalog(db.catalog);
const key = loadLocalKey(config.keyFile);

// which business this PC serves: its own database or the cloud says it, no file (pairing.ts); a PC set up by hand skips it
const pairing = config.slug ? null : await createPairing({ own: ownDatabase(config.adminDbUrl), key, cloudUrl: config.cloudUrl, cloudKey: config.cloudKey,
  now: () => loginNow() });   // the right time also while the clock is wrong (clock.ts, point 5); asked later: the clock starts below
// the files older versions kept it in, cloud logins among them
if (pairing) for (const f of ["pairing.json", "cloud-token", "sync-token"]) rmSync(join(config.dataDir, f), { force: true });

// NOTHING STOPS THE PROGRAM (guard.ts): from here on a background job that fails is logged for the developer and the rest
// goes on; every loop has its own next round. A failure before this line (no database, a failed migration) does end it: the
// launcher then starts it again or goes back to the version before
reportTo(async (what, e, at) => { const id = pairing?.identity(); if (id) await logProgramError(db, id.id_business, what, e, at); return !!id; });
logRestart = async (at) => { const id = pairing?.identity(); if (id) await logDatabaseRestarted(db, id.id_business, at); return !!id; };
process.on("unhandledRejection", (e) => failed("a background job", e));

// live updates: the tablets' WebSocket on the same address, fed by one LISTEN connection (live.ts); the same wake-up tells
// the sync worker a change was queued
let lifecycle: Lifecycle | null = null;
// the PC's clock against the cloud's (clock.ts, LOCAL CLOCK RULE)
const clock = config.cloudUrl ? startClock({ cloudUrl: config.cloudUrl, file: join(config.dataDir, "last-time"),
  onChange: () => lifecycle?.clockChanged(), onTrusted: () => lifecycle?.clockTrusted(),
  correct: installed && process.platform === "win32" ? () => runCommand("w32tm.exe", ["/resync", "/rediscover"]) : undefined,
  warn: async (here, real) => { const id = pairing?.identity(); if (id) await logClockDrift(db, id.id_business, here, real); return !!id; } }) : null;
/** The time staff logins and this PC's own cloud logins are judged with, in seconds: right also while the PC's clock is not (clock.ts, point 5). */
const loginNow = (): number => Math.floor((clock?.loginNow() ?? Date.now()) / 1000);
// cloud mode: staff log in through the cloud, so the PC also checks the cloud's own logins (its public keys: jwt.ts says when
// they are read)
// only this PC's own business's logins: the cloud signs every business's (jwt.ts)
const cloudVerifier = config.cloudUrl ? createCloudVerifier(config.cloudUrl, () => pairing?.state().id_business ?? null) : null;
if (cloudVerifier) {
  cloudVerifier.tick();
  setInterval(guarded("the cloud's public keys", () => cloudVerifier.tick()), 60_000).unref();
}
// whether the person behind a login may still use the app (staff-now.ts): every door and every live connection asks it
const staffNow = createStaffNow({ db, key, identity: () => identity(), now: loginNow, cloud: config.cloudUrl ? { url: config.cloudUrl, key: config.cloudKey } : undefined });
const live = createLive({ key, now: loginNow, mode: () => identity().mode ?? "local",
  verify: cloudVerifier ? (t, n) => (identity().mode === "cloud" ? cloudVerifier.verify(t, n) : null) : undefined,
  active: async (t, c) => (await staffNow(t, c)).active });
const listener = listen(config.dbUrl, live, () => lifecycle?.wake());

// the cloud: app orders with this PC's device token (orders.ts), its changes with its sync token (sync.ts).
// One shared reauth handler: if the cloud refuses either token (401 / PGRST301 / PGRST303), pairing.renew(true)
// fetches fresh tokens right away (at most once per 30 s) instead of waiting up to 12 hours.
const onAuthRefused = pairing ? createCloudReauth({
  renew: (force) => pairing.renew(force),
  hasToken: () => Boolean(pairing.login("server") && pairing.login("sync")),
  isStopped: () => pairing.stage() === "replaced" || pairing.stage() === "closed",
  onStateChange: () => { void lifecycle?.check(); },
}) : undefined;
const cloudAs = (kind: "server" | "sync") => (pairing ? createCloud({ url: config.cloudUrl, key: config.cloudKey,
  token: () => pairing.login(kind), business: () => pairing.identity()?.id_business ?? null, onAuthRefused }) : null);
const cloud = cloudAs("server"), syncCloud = cloudAs("sync");
const zone = createBusinessZone({ adminUrl: config.adminDbUrl, cloud });   // for the tickets
// the cloud's time also while this PC's clock is wrong (clock.ts): the approval time it gives the cloud, and the 12 hours it
// looks back over, are on the cloud's clock (the audit's 11, 2026-12-14)
const orders = cloud ? createOrders({ db, cloud, now: () => new Date(clock?.loginNow() ?? Date.now()),
  onStuckChange: (id_business) => live.deliver({ id_business, table: "reservation_order_pending", op: "UPDATE" }) }) : undefined;
// a hybrid tablet's push sign-up, passed on for the staff member this PC checked (push.ts)
const push = cloud ? createPushRelay({ db, cloud }) : undefined;
// a hybrid tablet's debt requests, passed on to the cloud, and the cloud's answers for closing a bill (debts.ts)
const debts = cloud ? createDebtRelay({ db, cloud }) : undefined;
// a hybrid tablet's Reservation history: who joined its bills with the app, asked of the cloud (history.ts)
const history = cloud ? createHistoryRelay({ db, cloud }) : undefined;
let stopOrders: (() => void) | null = null;

// a hybrid business's product photos, in the PC's own folder (photos.ts, IMAGE SYNC RULE)
const photoStore = createPhotoStore(join(config.dataDir, "photos"));
const photos = { store: photoStore };

// the receipt printers this PC reaches (printers.ts): for the tickets and for the Printers page
const printers = createPrinters({ helperDir: join(config.dataDir, "usb-printing") });

// pairing, the first copy and the sync worker, one after the other (lifecycle.ts); a PC set up by hand skips them
if (pairing && cloud && syncCloud) {
  lifecycle = startLifecycle({ db, dbUrl: config.dbUrl, adminUrl: config.adminDbUrl, migrationsDir: config.migrationsDir, pairing, cloud, syncCloud,
    version: config.version,
    clockTrusted: clock ? () => clock.trusted() : undefined,
    send: printers.send, zone, photos: photoStore, onCloudChange: (c) => live.deliver(c),
    onOlder: () => void updates?.check(),
    onOtherBusiness: () => { console.log("this PC serves another business now: starting the program again for it"); void stop(SWAP); },
    onReady: () => { if (!stopOrders && orders) stopOrders = keepHybridWork(); },
    appOrdersWaiting: orders ? () => orders.waiting() : undefined,
    // moved back to the cloud: the cloud approves the app orders itself now
    onMoved: () => { stopOrders?.(); stopOrders = null; },
    // switched off, or emptied to start again: nothing here may take an order or a payment any more
    onStopWork: () => { stopOrders?.(); stopOrders = null; },
    // signed out of its business: drop the old business's certificate and stop serving its HTTPS and emergency addresses
    // after a brief pause so the sign-out response reaches the setup page cleanly
    onSignOut: () => {
      const tlsDir = join(config.dataDir, "tls");
      const removeTls = () => { try { rmSync(tlsDir, { recursive: true, force: true }); } catch (e) { failed("removing the old certificate", e); } };
      const em = emergency; emergency = null; void em?.stop().catch((e) => failed("stopping emergency mode", e));
      setTimeout(() => {
        const h = https;
        // Drop active tablet sockets without permanently closing wss so re-pairing the same business keeps live updates working.
        live.disconnectAll();
        if (h) void h.stop().catch((e) => failed("stopping the secure address", e)).finally(() => { removeTls(); if (https === h) https = null; });
        else removeTls();
      }, 500).unref();
    } });
  console.log(`this PC's setup page: http://localhost:${config.port}/setup/`);
}
/** What a hybrid PC at work keeps in step with the cloud: the waiting app orders (orders.ts), the customers' "Ask for
 *  the bill" (bill-requests.ts) and their online payments (online-payments.ts). */
function keepHybridWork() {
  const stopOrderWatch = keepOrdersLive(cloud!, orders!, live.deliver);
  const asks = keepBillRequests({ db, cloud: cloud!, pcAheadMs: () => Date.now() - (clock?.loginNow() ?? Date.now()) });
  const paid = keepOnlinePayments({ db, cloud: cloud! });
  return () => { stopOrderWatch(); asks.stop(); paid.stop(); };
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

let emergency: Emergency | null = null;
// the network card tablets reach this PC on (network.ts). The route is looked up below, once the name and the emergency
// door exist, and again every minute: with several cards and no saved choice, nothing is published until the route is
// known, and then the name is pointed at once (not at the next 5 minutes).
const network = createNetwork({ file: join(config.dataDir, "network.json") });
// updates (updates.ts): only on an installed PC, which the launcher names (run.mjs); the release key comes from the install.
// FASOLYA_PLATFORM: to try the updates on a developer's computer, which no package is built for (the updater then fetches
// that platform's package, unpacks it and asks the launcher for it, exactly as on a shop PC)
const platform = (process.env.FASOLYA_PLATFORM?.trim() as Platform | undefined) || thisPlatform();
const updates = config.installDir && config.version && config.releasesUrl && platform
  ? startUpdates({ dataDir: config.dataDir, version: config.version, platform, releasesUrl: config.releasesUrl,
    publicKey: readFileSync(join(config.installDir, "release-key.pub"), "utf8"), runtimeDir,
    postgresFixes: postgresFixes(),
    // a second's wait: Update now's answer reaches the owner's screen before stop() closes every connection (without it they
    // saw "No internet connection" while the update was in fact starting)
    restart: () => { setTimeout(() => void stop(SWAP), 1000); } })
  : null;
// what every way in gets, whole before the first one is made: the emergency door takes a copy, so a part added later would be
// missing there (Readonly: nothing is). Example: the updates came later; a shop that always works on the emergency page was
// never told of a new version, and Update now said there was none
const handlerDeps: Readonly<Parameters<typeof createHandler>[0]> = { updates: updates ?? undefined, clockWrong: () => clock?.wrong() ?? false, now: loginNow, db, catalog, key, identity, appDir: config.appDir, orders, setup: lifecycle ?? undefined, printers, photos, push, staffNow,
  debts,
  history,
  cloud: cloudVerifier ? { url: config.cloudUrl, key: config.cloudKey, verify: (t: string, n: number) => (identity().mode === "cloud" ? cloudVerifier.verify(t, n) : null), ready: cloudVerifier.ready } : undefined,
  emergency: () => emergency?.status() ?? null,
  // a new choice points the name at once, and looks at the emergency door again (the address just became known)
  network: { status: () => network.status(), choose: (card: string) => { const ok = network.choose(card); if (ok) followRoute(); return ok; } } };
const handler = createHandler(handlerDeps);
const server = createServer(guarded("a request", cutUnread(handler), dropRequest));
server.on("upgrade", guarded("a live connection", (req, socket, head) => live.upgrade(req, socket, head), dropSocket));
// held by another program: everything else works on (port.ts); by another Fasolya: this copy stops
const ownPort = keepPort({ server, port: config.port, onTwin: () => void stop(1),
  warn: async (reason) => { const id = pairing?.identity(); if (id) await logPortBusy(db, id.id_business, config.port, reason); return !!id; } });

// emergency mode (emergency.ts): only a hybrid PC at work announces itself and keeps the plain door; the door's handler
// takes only its own logins, and only while it is open. Off with FASOLYA_EMERGENCY_PORT=0 (developing).
if (pairing && config.emergencyPort > 0) {
  const door = { open: () => emergency?.open() ?? false };
  const doorHandler = createHandler({ ...handlerDeps, door });
  const startWhenWorking = guarded("emergency mode", () => {
    const id = pairing.identity(), s = pairing.state();
    const working = !!id && s.local_ready && !s.replaced && s.sync_type === "hybrid" && lifecycle?.mode() === "local";
    if (working && !emergency) emergency = startEmergency({ slug: id.slug, port: config.emergencyPort, everyMs: config.emergencyLookMs, address: () => network.address(),
      handler: doorHandler, upgrade: (req, socket, head) => live.upgrade(req, socket, head, door) });
    if (!working && emergency) { void emergency.stop(); emergency = null; }
  });
  startWhenWorking();
  setInterval(startWhenWorking, 60_000).unref();
}

// the secure address <slug>.local.fasolya.com (https.ts): once the PC is paired and knows its name; off with
// FASOLYA_HTTPS_PORT=0 (developing). A PC switched off keeps it: staff still read what never reached the cloud there.
let https: Https | null = null;
if (pairing && cloud && config.httpsPort > 0) {
  const startWhenNamed = guarded("the secure address", () => {
    const id = pairing.identity();
    if (https || !id) return;
    https = startHttps({ dataDir: config.dataDir, slug: id.slug, port: config.httpsPort, handler, upgrade: (req, socket, head) => live.upgrade(req, socket, head),
      dns: (body) => cloud.fn("shop-pc-dns", body), staging: config.acmeStaging, address: () => network.address(),
      // a PC switched off gets no new certificate, and need not: nobody is told
      warn: async (days, reason) => { if (!pairing.state().replaced) await logCertificateNotRenewed(db, id.id_business, days, reason); } });
  });
  startWhenNamed();
  // every 5 seconds: a PC that serves a cloud business knows its name only once the cloud answered, a moment after the start
  setInterval(startWhenNamed, 5_000).unref();
}
/** Points the public name at the card in use, and looks at the emergency door again. Called when the route is known
 *  and when the owner chooses a card: not at the next 5 minutes, and not while the card is still unknown. */
function followRoute() { https?.point(); void emergency?.look(); }
void network.refresh().then(followRoute);
setInterval(() => void network.refresh().then(followRoute), 60_000).unref();
// everything above started: 2 minutes on, the launcher may count on this version (run.mjs). Why 2 minutes more: a version that
// starts and crashes at once does not work either
if (installed) setTimeout(guarded("telling the launcher this version works", () => {
  // just installed by the owner: PostgreSQL's waiting fixes belong to this moment too (Linux; updates.ts)
  if (markWorks(join(config.dataDir, "versions"), config.version)) postgresFixes()?.request?.();
}), 2 * 60_000).unref();

/** PostgreSQL's fixes. Linux: a request file the root helper watches (shop-pc/installer/deb: fasolya-postgres-fixes.path),
 *  and the result it writes back. Windows: the release carries them (postgres-windows.ts); only a failed switch is told. */
function postgresFixes() {
  if (process.platform === "win32") {
    return { last: () => { const f = postgresFailed(config.dataDir); return f ? { at: f.at, ok: false } : null; } };
  }
  if (process.platform !== "linux") return undefined;
  return {
    request: () => writeFileSync(join(config.dataDir, "postgres-fixes-request"), ""),
    last: () => { try { return JSON.parse(readFileSync(join(config.dataDir, "postgres-fixes-result.json"), "utf8")) as { at: number; ok: boolean }; } catch { return null; } },
  };
}

let stopping = false;
/** Stops cleanly: the tickets printing now are finished first (lifecycle.stop waits for the printer), then every
 *  connection; code SWAP tells the launcher to start the next version. At most 30 seconds. */
async function stop(code = 0) {
  if (stopping) return;
  stopping = true;
  setTimeout(() => process.exit(code), 30_000).unref();
  databaseWatch?.stop();
  updates?.stop();
  stopOrders?.();
  live.close();
  await lifecycle?.stop().catch(() => undefined);
  ownPort.stop();
  server.close();
  server.closeAllConnections();
  await Promise.all([listener.close(), db.close()]).catch(() => undefined);
  process.exit(code);
}
process.on("SIGINT", () => void stop());
process.on("SIGTERM", () => void stop());
