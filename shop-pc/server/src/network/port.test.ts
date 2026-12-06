// shop-pc/server/src/network/port.test.ts — the program's own port (port.ts) held by another program: Fasolya works on, takes the port
// once it is free and tells the developer once; held by another Fasolya: this copy stops. Guard: no file of the program opens
// a port in a way that ends the program when it is taken.
import { test } from "node:test";
import assert from "node:assert/strict";
import { createServer, type Server } from "node:http";
import { readdirSync, readFileSync } from "node:fs";
import type { AddressInfo } from "node:net";
import { keepPort } from "./port.ts";

const hold = (answer: string) => new Promise<{ s: Server; port: number }>((resolve) => {
  const s = createServer((_q, r) => r.end(answer));
  s.listen(0, "127.0.0.1", () => resolve({ s, port: (s.address() as AddressInfo).port }));
});
const free = (s: Server) => new Promise((r) => { s.close(r); s.closeAllConnections(); });
const until = async (ok: () => boolean) => { for (let i = 0; i < 200 && !ok(); i++) await new Promise((r) => setTimeout(r, 10)); };

test("another program holds the port: the program works on, says so once, and takes the port when it is free", async () => {
  const { s: other, port } = await hold("another program");
  const mine = createServer((_q, r) => r.end("fasolya"));
  const warned: string[] = [], said: string[] = [];
  let tries = 0, twin = false;
  // no business yet the first time: asked again at the next try
  const p = keepPort({ server: mine, port, retryMs: 20, onTwin: () => { twin = true; }, log: (m) => said.push(m),
    warn: async (r) => { if (++tries === 1) return false; warned.push(r); return true; } });
  await until(() => warned.length > 0);
  await new Promise((r) => setTimeout(r, 100));
  assert.equal(mine.listening, false);
  assert.deepEqual(warned, ["EADDRINUSE"], "the developer is told once, not at every try");
  assert.equal(said.length, 1, "and so is the PC's own log");
  assert.equal(twin, false, "not another Fasolya");
  await free(other);
  await until(() => mine.listening);
  assert.equal((mine.address() as AddressInfo).address, "127.0.0.1", "the setup page answers only on this computer");
  assert.equal(await (await fetch(`http://127.0.0.1:${port}/`)).text(), "fasolya", "the port is free: the setup page opens");
  p.stop();
  await free(mine);
});

test("another Fasolya holds the port: this copy stops, or every ticket would print twice", async () => {
  const { s: other, port } = await hold('{"stage":"ready"}');
  let twin = 0, warned = 0;
  const p = keepPort({ server: createServer(), port, retryMs: 10, onTwin: () => { twin++; }, warn: async () => { warned++; return true; }, log: () => undefined });
  await until(() => twin > 0);
  await new Promise((r) => setTimeout(r, 50));
  assert.deepEqual([twin, warned], [1, 0]);
  p.stop();
  await free(other);
});

test("stopped while it waits for the port: it never opens afterwards", async () => {
  const { s: other, port } = await hold("another program");
  const mine = createServer();
  const p = keepPort({ server: mine, port, retryMs: 30, onTwin: () => undefined, warn: async () => true, log: () => undefined });
  await new Promise((r) => setTimeout(r, 50));
  p.stop();
  await free(other);
  await new Promise((r) => setTimeout(r, 100));
  assert.equal(mine.listening, false);
});

test("guard: every file that opens a port handles one that is taken", () => {
  const dir = new URL("../", import.meta.url);   // the whole program, every folder
  const opens = readdirSync(dir, { recursive: true, encoding: "utf8" }).filter((f) => f.endsWith(".ts") && !f.endsWith(".test.ts"))
    .filter((f) => /\.(listen|bind)\(/.test(readFileSync(new URL(f, dir), "utf8")));
  assert.deepEqual(opens.filter((f) => !/\.(on|once)\("error"/.test(readFileSync(new URL(f, dir), "utf8"))), [], "no error handler: a taken port ends the program");
  assert.ok(opens.includes("network/port.ts") && opens.includes("network/https.ts") && opens.includes("network/emergency.ts"), "the guard sees them");
  assert.ok(!opens.includes("main.ts"), "main.ts opens its port through port.ts");
});
