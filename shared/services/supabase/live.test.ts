// shared/services/supabase/live.test.ts — live updates (live.ts): a staff tablet joins with its login from the first message.
// Found on the real cloud (2026-12-02): a screen opened right after the login joined without it, and the cloud kept the tablet
// as a stranger, sending it an empty "something changed" for every business's orders. The server here only records what the
// app's own services send; it answers nothing, so no business data is made up.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { createServer } from "node:http";
import type { AddressInfo } from "node:net";
import { createClient } from "@supabase/supabase-js";
import { WebSocketServer } from "ws";
import { supabaseBills } from "./bills.ts";
import { supabaseOnlineOrders } from "./online-orders.ts";

const part = (o: object) => Buffer.from(JSON.stringify(o)).toString("base64url");
const TOKEN = `${part({ alg: "HS256", typ: "JWT" })}.${part({ exp: 4_000_000_000 })}.c2ln`;
const pause = (ms: number) => new Promise((r) => setTimeout(r, ms));

for (const [name, service] of [["bills", supabaseBills], ["online orders", supabaseOnlineOrders]] as const) {
  test(`${name}: a tablet whose person logged in after the page opened joins with their login`, async () => {
    const server = createServer(), wss = new WebSocketServer({ server });
    const joins: (string | undefined)[] = [];
    wss.on("connection", (ws) => ws.on("message", (d) => {
      const [, , , event, payload] = JSON.parse(String(d)) as [string, string, string, string, { access_token?: string }];
      if (event === "phx_join") joins.push(payload.access_token);
    }));
    await new Promise<void>((r) => server.listen(0, "127.0.0.1", r));
    let login: string | null = null;   // the login page: nobody is logged in yet
    const client = createClient(`http://127.0.0.1:${(server.address() as AddressInfo).port}`, "key", { accessToken: async () => login });
    await pause(50);
    login = TOKEN;                     // the person logs in, and the first screen opens
    try {
      const db = service(client, () => {});
      const stop = db.watch(() => {});
      for (let i = 0; i < 100 && !joins.length; i++) await pause(20);
      stop();
      db.watch(() => {})();            // a screen left before it joined never joins
      await pause(100);
      assert.deepEqual(joins, [TOKEN]);
    } finally {
      client.realtime.disconnect();
      for (const c of wss.clients) c.terminate();
      wss.close(); server.close();
    }
  });
}

// guard: the next live screen goes through live.ts too. customer.ts is the one exception: its client keeps the customer's
// login itself and gives it to the live connection at sign-in
test("no service opens a live connection of its own", () => {
  const dir = new URL(".", import.meta.url);
  const own = readdirSync(dir).filter((f) => f.endsWith(".ts") && !f.endsWith(".test.ts") && /\.channel\(/.test(readFileSync(new URL(f, dir), "utf8")));
  assert.deepEqual(own.sort(), ["customer.ts", "live.ts"]);
});
