// apps/staff/app/sw.test.ts — what the staff app's offline worker (public/sw.js) keeps on a device: the app's own files, never
// the shop's data. The real file is run here with stand-ins for what only a browser has (its cache, its network).
// Why: the shop PC answers the data on the app's own address, so "this address's files" also matched the bills. Example: the
// shop PC is off, and the waiter's tablet goes on showing the tables of an hour ago as if they were now.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";

const HOME = "https://riva.local.fasolya.com";

/** The worker as a browser runs it: what it keeps, and the answer it gives a page (null: it leaves the request to the browser). */
function worker(had: string[] = []) {
  const stores = new Map<string, Map<string, Response>>(had.map((n) => [n, new Map()]));
  const on: Record<string, (e: unknown) => void> = {};
  let online = true;
  const key = (r: string | { url: string }) => new URL(typeof r === "string" ? r : r.url, HOME).href;
  vm.runInNewContext(readFileSync("apps/staff/public/sw.js", "utf8"), {
    URL, Response, Promise,
    self: { location: new URL(`${HOME}/sw.js`), clients: { claim: async () => {} }, skipWaiting: () => {},
      addEventListener: (name: string, f: (e: unknown) => void) => { on[name] = f; } },
    caches: {
      open: async (n: string) => {
        if (!stores.has(n)) stores.set(n, new Map());
        return { put: async (r: { url: string }, res: Response) => { stores.get(n)!.set(key(r), res); } };
      },
      keys: async () => [...stores.keys()],
      delete: async (n: string) => stores.delete(n),
      match: async (r: string | { url: string }) => [...stores.values()].map((s) => s.get(key(r))).find(Boolean)?.clone(),
    },
    fetch: async (r: { url: string }) => { if (!online) throw new TypeError("Failed to fetch"); return new Response(`now: ${r.url}`); },
  });
  return {
    stores,
    off: () => { online = false; },
    kept: () => [...stores.values()].flatMap((s) => [...s.keys()]),
    async ask(path: string, mode = "cors"): Promise<Response | undefined | null> {
      let answer: Promise<Response | undefined> | null = null;
      on.fetch({ request: { url: HOME + path, method: "GET", mode }, respondWith: (a: Promise<Response | undefined>) => { answer = a; } });
      const res = answer === null ? null : await (answer as Promise<Response | undefined>);
      await new Promise((r) => setImmediate(r));   // the copy is put away beside the answer
      return res;
    },
    async activate() { let done: Promise<unknown> = Promise.resolve(); on.activate({ waitUntil: (p: Promise<unknown>) => { done = p; } }); await done; },
  };
}

/** Every address the shop PC answers with something other than the app's files, read from its program, so a door added later is
 *  tried too. Not doors: "/setup" is the setup page itself, a file of the app; "/storage/" only picks an error's shape. */
const server = readFileSync("shop-pc/server/src/tablets/server.ts", "utf8");
const doors = [...new Set([...server.matchAll(/\bpath(?: === |\.startsWith\()"(\/[^"]+)"/g)].map((m) => m[1]))].filter((d) => d !== "/setup" && d !== "/storage/");

test("the shop PC's data doors are found", () => {
  for (const d of ["/rest/v1/", "/setup/v1/status", "/printers/v1/found", "/orders/v1/conflicts", "/storage/v1/"]) assert.ok(doors.includes(d), d);
});

for (const path of [...doors.map((d) => (d.endsWith("/") ? `${d}bill?select=*` : d)), "/auth/v1/user"]) {
  for (const mode of ["cors", "navigate"]) {
    test(`${path} (${mode}): never kept, and never answered by the worker`, async () => {
      const w = worker();
      assert.equal(await w.ask(path, mode), null);
      assert.deepEqual(w.kept(), []);
    });
  }
}

test("the app's own files are kept, and still open with no connection", async () => {
  const w = worker();
  const files: [string, string][] = [["/floor/", "navigate"], ["/setup/", "navigate"], ["/_next/static/a.js", "no-cors"],
    ["/types/restaurant/icon.svg", "no-cors"], ["/icon.svg", "no-cors"]];
  for (const [path, mode] of files) await w.ask(path, mode);
  w.off();
  for (const [path, mode] of files) assert.equal(await (await w.ask(path, mode))?.text(), `now: ${HOME}${path}`);
});

test("the copies an earlier version kept, bills among them, are deleted when this one starts", async () => {
  const w = worker(["fasolya-staff-1"]);
  await w.activate();
  assert.deepEqual([...w.stores.keys()], []);
});
