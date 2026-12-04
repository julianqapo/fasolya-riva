// shop-pc/server/src/photos.ts — a hybrid business's product photos on its shop PC (sql/RULES.md IMAGE SYNC RULE; design
// notes LOCAL START RULE step 4). The tablets add and see photos here, even without internet; the cloud gets them after.
//   - The store: one file per photo in the PC's own folder, at the path the database built (products/<product>/<id>.webp).
//   - The tablets' storage calls, answered the way Supabase Storage answers them, so the app's one adapter works unchanged:
//     a photo's file sent by a login that may add photos (check_photo_upload), links to show photos (signed by this PC,
//     an hour), and taking away the file of a photo already removed (the owner or staff with manage_menu only).
//   - The worker, every 30 seconds: sends each new photo to the cloud once its row is there, then marks it sent
//     (mark_product_image_sent); fetches from the cloud the files this PC does not have yet (a new or emptied PC); marks a
//     photo lost whose file is nowhere for 10 minutes (mark_product_image_lost); removes files whose photo was removed, here
//     and, once an hour, in the cloud (list_orphan_product_images).
//   - It starts once the tables are copied, so the business works at once and the photos follow (owner, 2026-12-01). While
//     photos are still to fetch it goes on at once, 4 side by side, and its progress (fetched of those to fetch, sent of
//     those to send) shows on this PC's setup page and, every 5 seconds, on the owner's Shop PC card (report_local_server).
import { createHmac, randomBytes, timingSafeEqual } from "node:crypto";
import { mkdirSync, readFileSync, readdirSync, renameSync, rmSync, statSync, writeFileSync, existsSync } from "node:fs";
import { dirname, join } from "node:path";
import type { Database } from "./db.ts";
import type { Cloud } from "./cloud.ts";
import { jobFailed } from "./guard.ts";

/** A photo's path as the database builds it: <business>/products/<product>/<photo>.webp (product_img_path_check). */
const CLOUD_PATH = /^(\d{1,18})\/(products\/\d{1,18}\/\d{1,18}\.webp)$/;
/** The bucket's own limit (0065): a photo is a WebP of at most 1 MB. */
export const MAX_PHOTO = 1024 * 1024;

/** A real WebP file: "RIFF", its size, "WEBP". Why: the PC serves what it keeps; an .html or .svg with a script must never
 *  be kept as a burger photo (the same reason as the bucket's own type limit). */
export const isWebp = (b: Buffer) => b.length >= 12 && b.length <= MAX_PHOTO && b.toString("latin1", 0, 4) === "RIFF" && b.toString("latin1", 8, 12) === "WEBP";

export type PhotoStore = ReturnType<typeof createPhotoStore>;

/** The PC's photo folder. Every call takes the cloud path and refuses anything that is not one (never a ".." or a name the
 *  database did not build), so no request can reach a file outside the folder. */
export function createPhotoStore(dir: string) {
  const file = (cloudPath: string): string | null => {
    const m = CLOUD_PATH.exec(cloudPath);
    return m ? join(dir, m[2]) : null;
  };
  return {
    /** The business the path belongs to, or null for a path the database never builds. */
    businessOf: (cloudPath: string): number | null => { const m = CLOUD_PATH.exec(cloudPath); return m ? Number(m[1]) : null; },
    has: (cloudPath: string) => { const f = file(cloudPath); return !!f && existsSync(f); },
    read: (cloudPath: string): Buffer | null => { const f = file(cloudPath); try { return f ? readFileSync(f) : null; } catch { return null; } },
    /** Written whole, forced to the disk, then named: a power cut never leaves half a photo, or an empty one, under its name. */
    write(cloudPath: string, bytes: Buffer) {
      const f = file(cloudPath);
      if (!f) throw new Error("not a photo path");
      mkdirSync(dirname(f), { recursive: true });
      const tmp = `${f}.${randomBytes(4).toString("hex")}.part`;
      writeFileSync(tmp, bytes, { mode: 0o600, flush: true });
      renameSync(tmp, f);
    },
    /** A photo, or the half-saved one (.part) a power cut or a full disk left beside it. */
    remove(cloudPath: string) {
      const part = /\.[0-9a-f]{8}\.part$/.exec(cloudPath)?.[0] ?? "";
      const f = file(cloudPath.slice(0, cloudPath.length - part.length));
      if (f) rmSync(f + part, { force: true });
    },
    /** Every photo file here, as products/<product>/<id>.webp, with when it was last written. */
    list(): { local: string; at: number }[] {
      const out: { local: string; at: number }[] = [];
      let products: string[] = [];
      try { products = readdirSync(join(dir, "products")); } catch { return out; }
      for (const p of products) {
        if (!/^\d+$/.test(p)) continue;
        for (const n of readdirSync(join(dir, "products", p))) {
          const local = `products/${p}/${n}`;
          try { out.push({ local, at: statSync(join(dir, local)).mtimeMs }); } catch { /* removed meanwhile */ }
        }
      }
      return out;
    },
    /** TRYING HYBRID AGAIN: an emptied PC keeps no photo of its old copy. */
    clear() { rmSync(dir, { recursive: true, force: true }); },
  };
}

/** The links that show a photo on a tablet: the path and an end time, signed with a key made at start (links end with a
 *  restart, as they end after an hour anyway; the screen asks for new ones). */
export function createPhotoLinks(now = () => Date.now()) {
  const key = randomBytes(32);
  const mac = (path: string, exp: number) => createHmac("sha256", key).update(`${path}\n${exp}`).digest("base64url");
  return {
    sign(path: string, seconds: number) { const exp = Math.floor(now() / 1000) + seconds; return `${exp}.${mac(path, exp)}`; },
    check(path: string, token: string) {
      const [e, m] = token.split(".");
      const exp = Number(e);
      if (!Number.isSafeInteger(exp) || exp < now() / 1000 || !m) return false;
      const want = Buffer.from(mac(path, exp)), got = Buffer.from(m);
      return want.length === got.length && timingSafeEqual(want, got);
    },
  };
}
export type PhotoLinks = ReturnType<typeof createPhotoLinks>;

type Row = { id: number; id_product: number; cloud_path: string; local_path: string | null; is_uploaded: boolean; queued: boolean };
const LOST_MS = 10 * 60_000;          // a file missing this long is lost (a tablet's Save takes seconds)
const LEFT_MS = 10 * 60_000;          // a file with no row this long was removed (a new one's row is always made first)
const CLOUD_SWEEP_MS = 60 * 60_000;   // the cloud's left files, once an hour
const DOWNLOADS = 40;                 // files fetched per round, so a removal or a new photo never waits long behind them
const AT_ONCE = 4;                    // files fetched side by side: a small file's time is mostly waiting for the cloud
const CATCH_UP_MS = 500;              // while photos are still to fetch, the next round starts almost at once
const REPORT_MS = 5_000;              // the photo progress goes to the owner's card every 5 seconds while photos move
/** After a failed try, as the sync worker waits (fail_sync_row): 10 s, 30 s, 1 min, 2 min, then every 5 min. */
const RETRY_MS = [10_000, 30_000, 60_000, 120_000, 300_000];

/** How far the photos are: fetched from the cloud of those to fetch (a new or emptied PC), sent to it of those to send. */
export type PhotoProgress = { fetched: number; to_fetch: number; sent: number; to_send: number };

export function startPhotoWorker(opts: { db: Database; cloud: Cloud; idBusiness: number; store: PhotoStore; sleepMs?: number;
  now?: () => number; log?: (m: string) => void; onRound?: () => void;
  /** the progress for the owner's card (report_local_server); a failure only waits for the next */
  report?: (p: PhotoProgress) => Promise<unknown> }) {
  const say = opts.log ?? ((m: string) => console.log(`photos: ${m}`));
  const now = opts.now ?? Date.now;
  const asPc = <T>(sql: string, params: unknown[]) =>
    opts.db.asLogin("fasolya_local_server", {}, async (q) => (await q(sql, params)).rows[0]?.r as T);
  const missingSince = new Map<number, number>();
  const tries = new Map<number, { n: number; next: number }>();
  let cloudSweptAt = 0, stopped = false, wakeUp: (() => void) | null = null;
  // the photos on the move: counted from the first one seen until none is left, so the bar fills once from 0 to 100%
  // (the business already works: the tables were copied first)
  let fetching: { done: number; total: number } | null = null, sending: { done: number; total: number } | null = null;
  // a photo the cloud has no file for (marked uploaded, its file gone) is still tried now and then, but not counted, so
  // the bar can finish
  const notInCloud = new Set<number>();
  let reportedAt = 0, reported = "", fetchedNow = 0;
  const progress = (): PhotoProgress | null => (fetching || sending
    ? { fetched: fetching?.done ?? 0, to_fetch: fetching?.total ?? 0, sent: sending?.done ?? 0, to_send: sending?.total ?? 0 } : null);
  /** To the owner's card: every 5 seconds while it changes, and always the last numbers (all done), so the card's bar ends. */
  async function tell(last = false) {
    const p = progress();
    if (!p || !opts.report) return;
    const key = JSON.stringify(p);
    if (key === reported || (!last && now() - reportedAt < REPORT_MS)) return;
    reportedAt = now();
    try { await opts.report(p); reported = key; } catch { /* the next report says it again */ }
  }
  const due = (id: number) => (tries.get(id)?.next ?? 0) <= now();
  const failed = (id: number) => {
    const n = (tries.get(id)?.n ?? 0) + 1;
    tries.set(id, { n, next: now() + RETRY_MS[Math.min(n, RETRY_MS.length) - 1] });
  };
  const sleep = (ms: number) => new Promise<void>((resolve) => {
    const t = setTimeout(() => { wakeUp = null; resolve(); }, ms);
    wakeUp = () => { clearTimeout(t); wakeUp = null; resolve(); };
  });

  async function round() {
    const began = now();
    const rows = await asPc<Row[]>("SELECT public.list_product_images($1) AS r", [opts.idBusiness]);
    // the bar's totals: what was moved since the first photo was seen, plus what is left now
    const fetchLeft = rows.filter((x) => x.is_uploaded && !notInCloud.has(x.id) && !opts.store.has(x.cloud_path)).length;
    const sendLeft = rows.filter((x) => x.local_path && !x.is_uploaded && opts.store.has(x.cloud_path)).length;
    if (fetchLeft) fetching = { done: fetching?.done ?? 0, total: (fetching?.done ?? 0) + fetchLeft };
    if (sendLeft) sending = { done: sending?.done ?? 0, total: (sending?.done ?? 0) + sendLeft };
    // new photos: the file goes after its row reached the cloud, so the cloud never holds a file without its row
    for (const r of rows.filter((x) => x.local_path && !x.is_uploaded)) {
      if (!opts.store.has(r.cloud_path)) {
        const since = missingSince.get(r.id) ?? now();
        missingSince.set(r.id, since);
        if (now() - since >= LOST_MS) {
          await asPc("SELECT public.mark_product_image_lost($1, $2) AS r", [opts.idBusiness, r.id]);
          missingSince.delete(r.id);
          say(`photo ${r.id} is lost: its file never arrived`);
        }
        continue;
      }
      missingSince.delete(r.id);
      if (r.queued || !due(r.id)) continue;
      try {
        await opts.cloud.putPhoto(r.cloud_path, opts.store.read(r.cloud_path)!);
        await asPc("SELECT public.mark_product_image_sent($1, $2) AS r", [opts.idBusiness, r.id]);
        tries.delete(r.id);
        if (sending) sending.done++;
        await tell();
      } catch (e) {
        failed(r.id);
        jobFailed(say, "sending a photo", e);
      }
    }
    // photos the cloud has and this PC does not (a new or emptied PC: LOCAL START RULE step 4), a few side by side
    fetchedNow = 0;
    const toFetch = rows.filter((x) => x.is_uploaded && !opts.store.has(x.cloud_path) && due(x.id)).slice(0, DOWNLOADS);
    for (let i = 0; i < toFetch.length; i += AT_ONCE) {
      await Promise.all(toFetch.slice(i, i + AT_ONCE).map(async (r) => {
        try {
          const bytes = await opts.cloud.getPhoto(r.cloud_path);
          if (!bytes || !isWebp(bytes)) {
            failed(r.id);
            // counted as to fetch, but the cloud has no file for it: off the bar, so the bar can finish
            if (!notInCloud.has(r.id)) { notInCloud.add(r.id); if (fetching) fetching.total--; }
            return;
          }
          opts.store.write(r.cloud_path, bytes);
          tries.delete(r.id);
          if (fetching && !notInCloud.delete(r.id)) fetching.done++;
          fetchedNow++;
        } catch (e) {
          failed(r.id);
          jobFailed(say, "fetching a photo", e);
        }
      }));
      await tell();
    }
    // all moved: the last numbers go to the owner's card (its bar ends), then no bar until the next photo
    const f = fetching as { done: number; total: number } | null, sd = sending as { done: number; total: number } | null;
    if ((f || sd) && (!f || f.done >= f.total) && (!sd || sd.done >= sd.total)) {
      await tell(true);
      fetching = null; sending = null;
    } else await tell();
    // files whose photo was removed, and half-saved ones: here at once (after a while, so a photo being added is never taken).
    // Counted from before the rows were read: a round that sends photos over weak internet takes many minutes, and a photo added
    // meanwhile is not among them. Example: Riva adds a photo at 12:01 while one round runs from 12:00 to 12:15: it was deleted
    const kept = new Set(rows.map((r) => r.cloud_path.replace(/^\d+\//, "")));
    for (const f of opts.store.list())
      if (!kept.has(f.local) && began - f.at > LEFT_MS) opts.store.remove(`${opts.idBusiness}/${f.local}`);
    // ... and in the cloud, once an hour (the cloud lists them: a removal cut off by a restart is found again)
    if (now() - cloudSweptAt >= CLOUD_SWEEP_MS) {
      cloudSweptAt = now();
      try {
        const left = await opts.cloud.rpc<string[]>("list_orphan_product_images", {});
        if (left.length) { await opts.cloud.removePhotos(left); say(`${left.length} removed photos taken out of the cloud`); }
      } catch (e) { jobFailed(say, "taking removed photos out of the cloud", e); }
    }
  }

  const done = (async () => {
    while (!stopped) {
      try { await round(); } catch (e) { jobFailed(say, "the photos", e); }
      opts.onRound?.();
      // catching up after a switch: the next round at once while photos are still to fetch and the last ones came (not
      // while the cloud cannot be reached: then the usual wait)
      const f = progress();   // read again: round() changed it
      const catchingUp = !!f && f.fetched < f.to_fetch && fetchedNow > 0;
      if (!stopped) await sleep(catchingUp ? CATCH_UP_MS : opts.sleepMs ?? 30_000);
    }
  })();

  return {
    /** Something changed in the database (live.ts wake-up): look now instead of at the next round. */
    wake() { wakeUp?.(); },
    /** How far the photos are (the shop PC's setup page); null when none is on the move. */
    progress,
    async stop() { stopped = true; wakeUp?.(); await done; },
  };
}
export type PhotoWorker = ReturnType<typeof startPhotoWorker>;
