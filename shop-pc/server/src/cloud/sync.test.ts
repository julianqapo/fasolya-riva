// shop-pc/server/src/cloud/sync.test.ts — unit tests for the sync worker's lock connection handling (sync.ts).
// Real PostgreSQL sync and barrier tests live in tests/shoppc.int.test.ts; this covers connection-event behavior that
// runs on every commit without a live database.
import { test } from "node:test";
import assert from "node:assert/strict";
import { EventEmitter } from "node:events";
import type pg from "pg";
import { startSync } from "./sync.ts";
import type { Database } from "../database/db.ts";
import { CloudError, type Cloud } from "./cloud.ts";

function fakeDb(): Database {
  return {
    asLogin: async (_r, _c, run) => run(async (sql) => {
      if (sql.includes("next_sync_batch")) return { rows: [{ r: [] }] } as unknown as pg.QueryResult;
      if (sql.includes("count_unsent_sync_rows")) return { rows: [{ r: 0 }] } as unknown as pg.QueryResult;
      return { rows: [{ r: { state: "unlocked" } }] } as unknown as pg.QueryResult;
    }),
    catalog: async () => ({ rows: [] }) as unknown as pg.QueryResult,
    close: async () => undefined,
  };
}

function fakeCloud(): Cloud {
  return {
    businessId: () => 1,
    rpc: async (name: string) => (name === "get_sync_position"
      ? { last_applied_queue_id: 0, sync_type: "hybrid", switch_requested_to: null }
      : {}) as never,
  } as unknown as Cloud;
}

class FakeLockClient extends EventEmitter {
  locked = 0;
  ended = false;
  async connect() {}
  async query(sql: string) {
    if (sql.includes("pg_try_advisory_lock")) {
      this.locked++;
      return { rows: [{ ok: true }] };
    }
    return { rows: [] };
  }
  async end() { this.ended = true; }
}

const waitFor = async (ok: () => boolean) => {
  for (let i = 0; i < 100 && !ok(); i++) await new Promise((r) => setTimeout(r, 10));
};

test("sync lock: clean 'end' on lockClient marks the lock lost and re-acquires it before syncing again", async (t) => {
  const clients: FakeLockClient[] = [], said: string[] = [];
  const sync = startSync({
    db: fakeDb(), dbUrl: "postgres://unused", cloud: fakeCloud(), idBusiness: 1,
    onReplaced: () => undefined, log: (m) => said.push(m), sleepMs: 60_000, relockMs: 10, reportMs: 60_000,
    openLockClient: (_url, onLost) => {
      const c = new FakeLockClient();
      if (onLost) c.on("error", onLost);
      clients.push(c);
      return c as unknown as pg.Client;
    },
  });
  t.after(() => sync.stop());

  await waitFor(() => clients.length === 1 && clients[0].locked === 1);
  // simulate PostgreSQL closing the idle lock connection cleanly (TCP FIN -> 'end', no 'error')
  clients[0].emit("end");
  await waitFor(() => clients.length === 2 && clients[1].locked === 1);

  assert.equal(clients.length, 2, "opened a fresh lock connection and re-acquired the advisory lock");
  assert.deepEqual(
    said.filter((m) => m.startsWith("lost the database connection that holds the sync lock")),
    ["lost the database connection that holds the sync lock (connection closed); taking it again"],
  );

  // error followed by end only logs and re-acquires once
  clients[1].emit("error", new Error("server closed the connection unexpectedly"));
  clients[1].emit("end");
  await waitFor(() => clients.length === 3 && clients[2].locked === 1);

  assert.equal(clients.length, 3, "re-acquired once on error+end");
  assert.equal(
    said.filter((m) => m.startsWith("lost the database connection that holds the sync lock")).length,
    2,
    "did not double-log when error was followed by end",
  );
});

test("finish_to_cloud: definite refusal resets mayHaveMoved so offline auto-unlock still works; lost reply keeps it locked", async (t) => {
  const runCase = async (finishErr: CloudError) => {
    let progressCalls = 0, finishCalls = 0, offline = false;
    const db: Database = {
      asLogin: async (_r, _c, run) => run(async (sql) => {
        if (sql.includes("next_sync_batch")) return { rows: [{ r: [] }] } as unknown as pg.QueryResult;
        if (sql.includes("count_unsent_sync_rows")) return { rows: [{ r: 0 }] } as unknown as pg.QueryResult;
        if (sql.includes("sync_barrier_lock")) return { rows: [{ r: { state: "locked", pending: 0 } }] } as unknown as pg.QueryResult;
        if (sql.includes("sync_barrier_progress")) {
          if (offline) { progressCalls++; return { rows: [{ r: { state: "timeout" } }] } as unknown as pg.QueryResult; }
          return { rows: [{ r: { state: "drained", pending: 0, total: 0 } }] } as unknown as pg.QueryResult;
        }
        return { rows: [{ r: null }] } as unknown as pg.QueryResult;
      }),
      catalog: async () => ({ rows: [] }) as unknown as pg.QueryResult,
      close: async () => undefined,
    };
    const cloud = {
      businessId: () => 1,
      rpc: async (name: string) => {
        if (offline) throw new CloudError("CLOUD_UNREACHABLE", 502, "offline");
        if (name === "get_sync_position") return { last_applied_queue_id: 0, sync_type: "hybrid", switch_requested_to: "cloud", switch_requested_at: "2026-12-26T00:00:00Z" };
        if (name === "switch_step") { finishCalls++; offline = true; throw finishErr; }
        return {};
      },
    } as unknown as Cloud;
    const sync = startSync({
      db, dbUrl: "postgres://unused", cloud, idBusiness: 1,
      onReplaced: () => undefined, log: () => undefined, sleepMs: 10, relockMs: 10, reportMs: 60_000,
      openLockClient: (_url, onLost) => {
        const c = new FakeLockClient();
        if (onLost) c.on("error", onLost);
        return c as unknown as pg.Client;
      },
    });
    t.after(() => sync.stop());
    await waitFor(() => finishCalls >= 1);
    await new Promise((r) => setTimeout(r, 60));
    await sync.stop();
    return progressCalls;
  };

  assert.ok(await runCase(new CloudError("PAYMENTS_IN_PROGRESS", 400)) >= 1, "definite refusal allows offline 5-minute auto-unlock");
  assert.ok(await runCase(new CloudError("SWITCH_BUSY", 400)) >= 1, "SWITCH_BUSY refusal allows offline 5-minute auto-unlock");
  assert.equal(await runCase(new CloudError("CLOUD_UNREACHABLE", 502)), 0, "lost reply keeps mayHaveMoved=true and never unlocks offline");
});
