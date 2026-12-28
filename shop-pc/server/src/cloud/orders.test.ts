// shop-pc/server/src/cloud/orders.test.ts — unit tests for hybrid app-order handling: SYNC_LOCKDOWN vs permanent refusals
// (0443), stuck orders never retrying when stock returns, per-product locking during Steps 1–3, and productIdsForRpc.
// Real PostgreSQL tests live in orders.int.test.ts; these run on every commit without a database.
import { test } from "node:test";
import assert from "node:assert/strict";
import { Readable } from "node:stream";
import type { IncomingMessage, ServerResponse } from "node:http";
import type pg from "pg";
import { createOrders, keepOrdersLive } from "./orders.ts";
import { createHandler, productIdsForRpc } from "../tablets/server.ts";
import { signJwt } from "../tablets/jwt.ts";
import { claimsFor } from "../../../../cloud/functions/staff-login/login.ts";
import type { Database } from "../database/db.ts";
import type { Catalog } from "../database/schema.ts";
import type { Cloud } from "./cloud.ts";
import type { Claims } from "../tablets/jwt.ts";

type Row = {
  id: number; status: string; id_product: number; quantity: number; note: string | null; price_shown: number;
  order_type: "on_site" | "takeaway" | "delivery"; id_customer: string | null; id_reservation: number | null;
  delivery_phone: string | null; delivery_address: string | null; is_gift_wish: boolean;
  id_customer_gifter: string | null; id_reservation_gifter: number | null; order_group: string;
  id_staff_approved: number | null; approved_at: string | null;
};

function dbError(code: string) {
  return Object.assign(new Error(code), { code: "23514", detail: JSON.stringify({ code }) });
}

function makeRow(id: number, group: string, status = "approved", idProduct = 1000): Row {
  return {
    id, status, id_product: idProduct, quantity: 1, note: null, price_shown: 5000,
    order_type: "takeaway", id_customer: "00000000-0000-4000-8000-0000000000c1", id_reservation: null,
    delivery_phone: null, delivery_address: null, is_gift_wish: false,
    id_customer_gifter: null, id_reservation_gifter: null, order_group: group,
    id_staff_approved: status === "approved" ? 1000 : null,
    approved_at: status === "approved" ? new Date().toISOString() : null,
  };
}

function harness(rows: Row[], onApprove: (ids: number[], attempt: number) => number, onSetStatus?: () => void | Promise<void>,
  onStuckChange?: (biz: number) => void, now?: () => Date) {
  const placed = new Set<number>();
  let approveCalls = 0;
  const db: Database = {
    asLogin: async (_role, _claims, run) => {
      const snapshot = new Set(placed);
      try {
        return await run(async (sql, params) => {
          if (sql.includes("fn_rls_staff_business_with")) return { rows: [{ r: "1" }] } as unknown as pg.QueryResult;
          if (sql.includes("list_app_order_lines")) {
            const ids = (params?.[1] as number[] | undefined) ?? [];
            const found = ids.filter((id) => placed.has(id)).map((id) => ({
              id_pending: id, id_line: id, id_reservation: 1, id_staff: 1000,
              created_at: new Date().toISOString(), is_open: true, is_deleted: false,
            }));
            return { rows: [{ r: found }] } as unknown as pg.QueryResult;
          }
          if (sql.includes("approve_online_order")) {
            const lines = JSON.parse(String(params?.[2] ?? "[]")) as { id_pending: number }[];
            const ids = lines.map((l) => l.id_pending);
            const bill = onApprove(ids, ++approveCalls);
            for (const id of ids) placed.add(id);
            return { rows: [{ r: { id_reservation: bill, approved: ids } }] } as unknown as pg.QueryResult;
          }
          return { rows: [{ r: null }] } as unknown as pg.QueryResult;
        });
      } catch (e) {
        // roll back placed on transaction abort (including step 1's UNDO)
        placed.clear();
        for (const id of snapshot) placed.add(id);
        throw e;
      }
    },
    catalog: async () => ({ rows: [] }) as unknown as pg.QueryResult,
    close: async () => undefined,
  };
  const cloud = {
    businessId: () => 1,
    read: async (_table: string, search: URLSearchParams) => {
      const g = search.get("order_group"), st = search.get("status");
      let out = rows;
      if (g) out = out.filter((r) => `eq.${r.order_group}` === g);
      if (st) out = out.filter((r) => `eq.${r.status}` === st);
      return { status: 200, contentRange: null, body: JSON.stringify(out) };
    },
    rpc: async (_name: string, body: Record<string, unknown>) => {
      await onSetStatus?.();
      const items = body.p_items as { id: number; status: string; id_staff?: number; approved_at?: string }[];
      for (const x of items) {
        const r = rows.find((y) => y.id === x.id);
        if (r && r.status === "pending") Object.assign(r, { status: x.status, id_staff_approved: x.id_staff ?? null, approved_at: x.approved_at ?? null });
      }
      return items.map((x) => ({ id: x.id, status: rows.find((y) => y.id === x.id)?.status }));
    },
  } as unknown as Cloud;
  return { orders: createOrders({ db, cloud, onStuckChange, now }), placed, approveCalls: () => approveCalls };
}

test("SYNC_LOCKDOWN on a newly-approved dish holds the move (waiting=true) and is never marked stuck", async () => {
  const rows = [makeRow(101, "11111111-1111-4111-8111-111111111111")];
  let locked = true;
  const { orders, placed } = harness(rows, () => {
    if (locked) throw dbError("SYNC_LOCKDOWN");
    return 42;
  });

  // while locked: must wait (not treat SYNC_LOCKDOWN as a permanent bill refusal) and must not add to stuck
  assert.equal(await orders.waiting(), true, "unplaced approved dish hitting SYNC_LOCKDOWN holds the move");
  assert.deepEqual(orders.stuck(), [], "SYNC_LOCKDOWN is temporary, never a dish conflict");
  assert.equal(placed.has(101), false);

  // once lockdown lifts: places the dish on a bill and stops waiting
  locked = false;
  assert.equal(await orders.waiting(), false, "once unlocked, the dish is placed and the move may continue");
  assert.equal(placed.has(101), true);
  assert.deepEqual(orders.stuck(), []);
});

test("a dish already permanently refused (BILL_CLOSED) keeps its stuck state across lockdown and never blocks the move", async () => {
  const gStuck = "22222222-2222-4222-8222-222222222222";
  const gFresh = "33333333-3333-4333-8333-333333333333";
  const rows = [makeRow(201, gStuck)];
  let locked = false;
  const { orders, placed } = harness(rows, (ids) => {
    if (locked) throw dbError("SYNC_LOCKDOWN");
    if (ids.includes(201)) throw dbError("BILL_CLOSED");
    return 55;
  });

  // unlocked: 201 is permanently refused (BILL_CLOSED) -> marked stuck, does not hold the move
  assert.equal(await orders.waiting(), false, "permanent refusal does not hold the move");
  assert.deepEqual(orders.stuck().map((s) => s.row.id), [201]);

  // now locked during drain: 201 was already permanently refused -> stays stuck and still does NOT hold the move
  locked = true;
  assert.equal(await orders.waiting(), false, "already-stuck dish hitting SYNC_LOCKDOWN does not loop the move");
  assert.deepEqual(orders.stuck().map((s) => s.row.id), [201], "conflict card stays intact during lockdown");

  // if a newly-approved unplaced dish also exists while locked: 201 stays stuck, 301 is NOT stuck, and waiting=true
  rows.push(makeRow(301, gFresh));
  assert.equal(await orders.waiting(), true, "new unplaced dish holds the move even beside an already-stuck dish");
  assert.deepEqual(orders.stuck().map((s) => s.row.id), [201], "only the permanently refused dish is in stuck");

  // once unlocked: 301 is placed, 201 stays stuck, move may proceed
  locked = false;
  assert.equal(await orders.waiting(), false);
  assert.equal(placed.has(301), true);
  assert.deepEqual(orders.stuck().map((s) => s.row.id), [201]);
});

test("approve() step 3 hitting SYNC_LOCKDOWN propagates the refusal without marking the order stuck", async () => {
  const group = "44444444-4444-4444-8444-444444444444";
  const rows = [makeRow(401, group, "pending")];
  let locked = false;
  // step 1 (tryOn) runs unlocked; lockdown engages right after step 2 (cloud approve), before step 3 (putOn)
  const { orders, placed } = harness(rows, () => {
    if (locked) throw dbError("SYNC_LOCKDOWN");
    return 77;
  }, () => { locked = true; });
  const claims = { id_business: 1, id_staff: 1000 } as Claims;

  await assert.rejects(orders.approve(claims, { p_order_group: group }), (e: { detail?: string }) =>
    Boolean(e.detail && JSON.parse(e.detail).code === "SYNC_LOCKDOWN"));
  assert.deepEqual(orders.stuck(), [], "step 3 SYNC_LOCKDOWN must not mark the dish stuck");
  assert.equal(await orders.waiting(), true, "waiting() holds the move until lockdown lifts");

  locked = false;
  assert.equal(await orders.waiting(), false, "once unlocked, waiting() places the dish on a bill");
  assert.equal(placed.has(401), true);
});

test("a dish permanently refused for INSUFFICIENT_STOCK is never retried when stock returns", async () => {
  const group = "55555555-5555-4555-8555-555555555555";
  const rows = [makeRow(501, group, "approved", 1000)];
  let stock = 0;
  const { orders, placed, approveCalls } = harness(rows, () => {
    if (stock < 1) throw dbError("INSUFFICIENT_STOCK");
    stock--;
    return 88;
  });

  // First check: fails INSUFFICIENT_STOCK -> recorded in stuck, nothing placed
  await assert.rejects(orders.check(), (e: { detail?: string }) =>
    Boolean(e.detail && JSON.parse(e.detail).code === "INSUFFICIENT_STOCK"));
  assert.equal(placed.has(501), false);
  assert.deepEqual(orders.stuck().map((s) => s.row.id), [501]);
  assert.equal(approveCalls(), 1);

  // New stock arrives later: check() must NOT retry the already-stuck dish or create a ghost bill
  stock = 10;
  await orders.check();
  assert.equal(approveCalls(), 1, "putOn must not be called again for an already-stuck dish");
  assert.equal(placed.has(501), false, "stuck dish must never resurrect when stock returns");
  assert.equal(stock, 10, "new stock stays untouched");
  assert.deepEqual(orders.stuck().map((s) => s.row.id), [501], "conflict card stays visible until 12h expiry");
  assert.equal(await orders.waiting(), false, "already-stuck dish never holds a mode switch");
});

test("transient Postgres SQLSTATEs (statement_timeout 57014, deadlock 40P01) stay retriable and never mark stuck", async () => {
  const group = "66666666-6666-4666-8666-666666666666";
  const rows = [makeRow(601, group, "approved", 1000)];
  let transientCode: string | null = "57014";
  const { orders, placed } = harness(rows, () => {
    if (transientCode) throw Object.assign(new Error("timeout"), { code: transientCode });
    return 91;
  });

  assert.equal(await orders.waiting(), true, "57014 holds the move and waits for retry");
  assert.deepEqual(orders.stuck(), [], "57014 is never marked as a dish conflict");
  transientCode = "40P01";
  assert.equal(await orders.waiting(), true, "40P01 holds the move and waits for retry");
  assert.deepEqual(orders.stuck(), [], "40P01 is never marked as a dish conflict");

  transientCode = null;
  assert.equal(await orders.waiting(), false, "once transient error clears, dish is placed cleanly");
  assert.equal(placed.has(601), true);
  assert.deepEqual(orders.stuck(), []);
});

test("per-product lock serializes two concurrent online approvals for the last unit (no race, no stuck order)", async () => {
  const g1 = "77777777-7777-4777-8777-777777777771";
  const g2 = "77777777-7777-4777-8777-777777777772";
  const rows = [makeRow(701, g1, "pending", 1000), makeRow(702, g2, "pending", 1000)];
  let stock = 1;
  // Simulate rollback on step 1 (tryOn) by restoring stock on transaction abort (UNDO / error).
  let inFlightCloud = 0;
  let maxConcurrentCloud = 0;
  const db: Database = {
    asLogin: async (_role, _claims, run) => {
      const savedStock = stock;
      try {
        return await run(async (sql, params) => {
          if (sql.includes("fn_rls_staff_business_with")) return { rows: [{ r: "1" }] } as unknown as pg.QueryResult;
          if (sql.includes("list_app_order_lines")) return { rows: [{ r: [] }] } as unknown as pg.QueryResult;
          if (sql.includes("approve_online_order")) {
            const lines = JSON.parse(String(params?.[2] ?? "[]")) as { id_pending: number }[];
            if (stock < 1) throw dbError("INSUFFICIENT_STOCK");
            stock -= 1;
            return { rows: [{ r: { id_reservation: 100 + lines[0].id_pending, approved: lines.map((l) => l.id_pending) } }] } as unknown as pg.QueryResult;
          }
          return { rows: [{ r: null }] } as unknown as pg.QueryResult;
        });
      } catch (e) {
        stock = savedStock;
        throw e;
      }
    },
    catalog: async () => ({ rows: [] }) as unknown as pg.QueryResult,
    close: async () => undefined,
  };
  const cloud = {
    businessId: () => 1,
    read: async (_table: string, search: URLSearchParams) => {
      const g = search.get("order_group");
      return { status: 200, contentRange: null, body: JSON.stringify(g ? rows.filter((r) => `eq.${r.order_group}` === g) : rows) };
    },
    rpc: async (_name: string, body: Record<string, unknown>) => {
      inFlightCloud++;
      maxConcurrentCloud = Math.max(maxConcurrentCloud, inFlightCloud);
      await new Promise((r) => setTimeout(r, 25));   // realistic cloud roundtrip window
      inFlightCloud--;
      const items = body.p_items as { id: number; status: string; id_staff?: number; approved_at?: string }[];
      for (const x of items) {
        const r = rows.find((y) => y.id === x.id);
        if (r && r.status === "pending") Object.assign(r, { status: x.status, id_staff_approved: x.id_staff ?? null, approved_at: x.approved_at ?? null });
      }
      return items.map((x) => ({ id: x.id, status: rows.find((y) => y.id === x.id)?.status }));
    },
  } as unknown as Cloud;
  const orders = createOrders({ db, cloud });
  const claims = { id_business: 1, id_staff: 1000 } as Claims;

  const [r1, r2] = await Promise.allSettled([
    orders.approve(claims, { p_order_group: g1 }),
    orders.approve(claims, { p_order_group: g2 }),
  ]);
  assert.equal(maxConcurrentCloud, 1, "second approval waited on product lock before hitting the cloud");
  assert.equal([r1, r2].filter((r) => r.status === "fulfilled").length, 1, "exactly one approval succeeds");
  const rejected = [r1, r2].find((r) => r.status === "rejected") as PromiseRejectedResult;
  assert.equal(JSON.parse((rejected.reason as { detail: string }).detail).code, "INSUFFICIENT_STOCK");
  assert.equal(stock, 0);
  assert.deepEqual(rows.map((r) => r.status).sort(), ["approved", "pending"], "losing order stays pending on the cloud");
  assert.deepEqual(orders.stuck(), [], "zero stuck orders");
});

test("withProducts blocks same-product local sale during Step 2, never blocks unrelated products, and never deadlocks", async () => {
  const g1 = "88888888-8888-4888-8888-888888888881";
  const rows = [makeRow(801, g1, "pending", 1000)];
  let releaseCloud!: () => void;
  let cloudStarted!: () => void;
  const cloudInFlight = new Promise<void>((r) => { cloudStarted = r; });
  const cloudWait = new Promise<void>((r) => { releaseCloud = r; });
  const events: string[] = [];

  const { orders } = harness(rows, (_ids, attempt) => {
    events.push(`approve:${attempt}`);
    return 99;
  }, async () => {
    events.push("cloud:start");
    cloudStarted();
    await cloudWait;
    events.push("cloud:end");
  });
  const claims = { id_business: 1, id_staff: 1000 } as Claims;

  const approving = orders.approve(claims, { p_order_group: g1 });
  await cloudInFlight;

  // Unrelated product 2000 must finish immediately while product 1000 is held in Step 2
  let otherDone = false;
  await orders.withProducts([2000], async () => { otherDone = true; events.push("other:done"); });
  assert.equal(otherDone, true, "unrelated product never waits for product 1000");

  // Same product 1000 must wait until Step 3 finishes
  let sameStarted = false;
  const sameSale = orders.withProducts([1000], async () => { sameStarted = true; events.push("same:done"); });
  await new Promise((r) => setTimeout(r, 15));
  assert.equal(sameStarted, false, "same-product local sale waits while online approval is in Step 2");

  releaseCloud();
  await Promise.all([approving, sameSale]);
  assert.equal(sameStarted, true);
  assert.deepEqual(events, ["approve:1", "cloud:start", "other:done", "cloud:end", "approve:2", "same:done"]);

  // Multi-product reversed order ([10, 20] vs [20, 10]) never deadlocks, and errors always release locks
  await assert.rejects(orders.withProducts([20, 10], async () => { throw new Error("boom"); }), /boom/);
  const orderLog: string[] = [];
  await Promise.all([
    orders.withProducts([10, 20], async () => { orderLog.push("a:start"); await new Promise((r) => setTimeout(r, 10)); orderLog.push("a:end"); }),
    orders.withProducts([20, 10], async () => { orderLog.push("b:start"); orderLog.push("b:end"); }),
  ]);
  assert.deepEqual(orderLog, ["a:start", "a:end", "b:start", "b:end"], "multi-product calls serialize cleanly without deadlock");
});

test("keepOrdersLive notifies tablets when a check adds a conflict card", async () => {
  const group = "99999999-9999-4999-8999-999999999999";
  const rows = [makeRow(901, group, "approved", 1000)];
  let connected!: () => void;
  const told: string[] = [];
  const { orders } = harness(rows, () => { throw dbError("INSUFFICIENT_STOCK"); });
  const fakeWatchCloud = {
    businessId: () => 1,
    watch: (_t: string, _onChange: unknown, onConnect: () => void) => { connected = onConnect; return () => undefined; },
  } as unknown as Cloud;
  const stop = keepOrdersLive(fakeWatchCloud, orders, (c) => told.push(c.op), 60_000);
  try {
    connected();
    await new Promise((r) => setTimeout(r, 20));
    assert.equal(orders.stuck().length, 1);
    assert.equal(told.length, 2, "initial connect UPDATE plus second UPDATE once conflict card appeared");
  } finally {
    stop();
  }
});

test("approve() Step 3 permanent refusal calls onStuckChange so open tablets immediately show the conflict card", async () => {
  const group = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
  const rows = [makeRow(950, group, "pending", 1000)];
  const notified: number[] = [];
  const { orders } = harness(rows, (_ids, attempt) => {
    if (attempt === 1) return 1; // Step 1 TRY passes
    throw dbError("INSUFFICIENT_STOCK"); // Step 3 fails permanently (e.g. damage recorded mid-Step 2)
  }, undefined, (biz) => notified.push(biz));

  await assert.rejects(
    orders.approve({ id_business: 1, id_staff: 1000, role: "authenticated", exp: 9e9 } as never, { p_order_group: group, p_rejected: [] }),
    (e: unknown) => (e as { detail?: string }).detail?.includes("INSUFFICIENT_STOCK") ?? false,
  );
  assert.equal(orders.stuck().length, 1);
  assert.deepEqual(notified, [1], "tablets notified as soon as Step 3 adds a conflict card");
});

test("approve() finish() notifies onStuckChange and conflicts() expires cards past 12h even while offline", async () => {
  const group = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb";
  let clock = Date.now();
  const rows = [
    { ...makeRow(960, group, "approved", 1000), approved_at: new Date(clock).toISOString() },
    makeRow(961, group, "pending", 1001),
  ];
  const notified: number[] = [];
  const { orders } = harness(rows, () => { throw dbError("INSUFFICIENT_STOCK"); }, undefined,
    (biz) => notified.push(biz), () => new Date(clock));

  await assert.rejects(
    orders.approve({ id_business: 1, id_staff: 1000, role: "authenticated", exp: 9e9 } as never, { p_order_group: group, p_rejected: [] }),
    (e: unknown) => (e as { detail?: string }).detail?.includes("INSUFFICIENT_STOCK") ?? false,
  );
  assert.deepEqual(notified, [1], "finish() inside approve() notifies tablets when an earlier dish gets stuck");
  const claims = { id_business: 1, id_staff: 1000, role: "authenticated", exp: 9e9 } as never;
  assert.equal((await orders.conflicts(claims)).length, 1, "conflict visible within 12h");
  clock += 12 * 60 * 60_000 + 1;
  assert.equal((await orders.conflicts(claims)).length, 0, "conflict expires past 12h even if check() could not run");
});

test("productIdsForRpc extracts product ids safely and ignores garbage or oversized inputs", () => {
  assert.deepEqual(productIdsForRpc("send_order", { p_lines: [{ id_product: 10 }, { id_product: "20" }, { id_product: -1 }, { id_product: null }, "bad"] }), [10, 20]);
  assert.deepEqual(productIdsForRpc("set_product_price", { p_id_product: 42 }), [42]);
  assert.deepEqual(productIdsForRpc("update_product", { p_id_product: "43" }), [43]);
  assert.deepEqual(productIdsForRpc("close_bill", { p_id_product: 42 }), []);
  assert.deepEqual(productIdsForRpc("send_order", { p_lines: "not-an-array" }), []);
  assert.deepEqual(productIdsForRpc("send_order", { p_lines: Array.from({ length: 1001 }, () => ({ id_product: 1 })) }), [], "oversized send_order skips locking");
});

test("server.ts routes send_order through orders.withProducts so a table sale cannot steal the last unit mid-approval", async () => {
  const KEY = "orders-handler-test-key-".padEnd(48, "k");
  const group = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa";
  const rows = [makeRow(1001, group, "pending", 1000)];
  let stock = 1;
  let releaseCloud!: () => void;
  let cloudStarted!: () => void;
  const cloudInFlight = new Promise<void>((r) => { cloudStarted = r; });
  const cloudWait = new Promise<void>((r) => { releaseCloud = r; });
  const db: Database = {
    asLogin: async (_role, _claims, run) => {
      const saved = stock;
      try {
        return await run(async (sql, params) => {
          if (sql.includes("fn_rls_staff_business_with")) return { rows: [{ r: "1" }] } as unknown as pg.QueryResult;
          if (sql.includes("list_app_order_lines")) return { rows: [{ r: [] }] } as unknown as pg.QueryResult;
          if (sql.includes("approve_online_order")) {
            if (stock < 1) throw dbError("INSUFFICIENT_STOCK");
            stock -= 1;
            return { rows: [{ r: { id_reservation: 700, approved: [1001] } }] } as unknown as pg.QueryResult;
          }
          if (sql.includes('"send_order"')) {
            if (stock < 1) throw dbError("INSUFFICIENT_STOCK");
            stock -= 1;
            return { rows: [{ body: JSON.stringify({ id_reservation_order: [1] }) }] } as unknown as pg.QueryResult;
          }
          void params;
          return { rows: [{ r: null }] } as unknown as pg.QueryResult;
        });
      } catch (e) {
        stock = saved;
        throw e;
      }
    },
    catalog: async () => ({ rows: [] }) as unknown as pg.QueryResult,
    close: async () => undefined,
  };
  const cloud = {
    businessId: () => 1,
    read: async (_table: string, search: URLSearchParams) => {
      const g = search.get("order_group");
      return { status: 200, contentRange: null, body: JSON.stringify(g ? rows.filter((r) => `eq.${r.order_group}` === g) : rows) };
    },
    rpc: async (_name: string, body: Record<string, unknown>) => {
      cloudStarted();
      await cloudWait;
      const items = body.p_items as { id: number; status: string; id_staff?: number; approved_at?: string }[];
      for (const x of items) {
        const r = rows.find((y) => y.id === x.id);
        if (r && r.status === "pending") Object.assign(r, { status: x.status, id_staff_approved: x.id_staff ?? null, approved_at: x.approved_at ?? null });
      }
      return items.map((x) => ({ id: x.id, status: rows.find((y) => y.id === x.id)?.status }));
    },
  } as unknown as Cloud;
  const orders = createOrders({ db, cloud });
  const catalog: Catalog = {
    columns: new Map(),
    foreignKeys: [],
    functions: new Map([["send_order", [{
      name: "send_order",
      args: [
        { name: "p_request_key", type: "uuid", hasDefault: false },
        { name: "p_id_reservation", type: "bigint", hasDefault: false },
        { name: "p_lines", type: "jsonb", hasDefault: false },
      ],
      shape: "scalar",
    }]]]),
  };
  const handler = createHandler({
    db, catalog, key: KEY, appDir: "/nonexistent", orders,
    identity: () => ({ slug: "riva", type: "restaurant", ready: true }),
  });
  const token = await signJwt(claimsFor(1, 1000, Math.floor(Date.now() / 1000), "sess"), KEY);
  const callRpc = (rpc: string, body: unknown) => new Promise<{ status: number; body: Record<string, unknown> }>((resolve, reject) => {
    const req = Readable.from([Buffer.from(JSON.stringify(body))]) as unknown as IncomingMessage;
    req.method = "POST";
    req.url = `/rest/v1/rpc/${rpc}`;
    req.headers = { "content-type": "application/json", authorization: `Bearer ${token}` };
    (req as { socket?: unknown }).socket = { remoteAddress: "127.0.0.1" };
    let status = 200;
    const chunks: string[] = [];
    const res = {
      headersSent: false,
      writeHead(code: number) { status = code; res.headersSent = true; return res; },
      end(chunk?: string) { if (chunk) chunks.push(String(chunk)); resolve({ status, body: JSON.parse(chunks.join("") || "{}") }); },
      destroy() { reject(new Error("destroyed")); },
    };
    void handler(req, res as unknown as ServerResponse);
  });

  const approving = callRpc("approve_online_order_cloud", { p_order_group: group });
  await cloudInFlight;
  const tableSale = callRpc("send_order", {
    p_request_key: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb",
    p_id_reservation: 1,
    p_lines: [{ id_product: 1000, quantity: 1 }],
  });
  await new Promise((r) => setTimeout(r, 15));
  releaseCloud();

  const [approvedRes, tableRes] = await Promise.all([approving, tableSale]);
  assert.equal(approvedRes.status, 200, "online approval succeeds cleanly");
  assert.equal(tableRes.status, 400, "table send_order waited for approval and got refused cleanly");
  assert.equal(JSON.parse(String(tableRes.body.details)).code, "INSUFFICIENT_STOCK");
  assert.equal(stock, 0);
  assert.deepEqual(orders.stuck(), [], "no stuck dish conflict");
});
