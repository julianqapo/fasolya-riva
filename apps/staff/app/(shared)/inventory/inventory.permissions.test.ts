// apps/staff/app/(shared)/inventory/inventory.permissions.test.ts — every Inventory button that changes stock is faded for a
// login without its permission, and its help names that permission (owner, 2026-12-09). Why: the page showed all five to
// everyone; a waiter allowed only stock outs opened Correct, guessed a total on an empty pad, and got "no permission".
// Reads the source: which permission each button needs is in the code, not in a database answer.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const read = (f: string) => readFileSync(join(import.meta.dirname, f), "utf8");
// each button that changes stock, and the permission its database function checks (sql/rpc: fn_record_movement and
// cancel_movement: stock_loss; correct_batch, delete_unused_batch and receive_stock: receive_stock)
const NEEDS: Record<string, "loss" | "receive"> = { "batch-loss": "loss", loss: "loss", "batch-correct": "receive", "batch-remove": "receive", produce: "receive" };
const CODE = { loss: "stock_loss", receive: "receive_stock" } as const;

test("the page reads both stock permissions once, the owner holding all", () => {
  const src = read("inventory.logic.ts");
  assert.match(src, /db\.staff\.holds\(session\.idStaff, "stock_loss"\)/);
  assert.match(src, /db\.staff\.holds\(session\.idStaff, "receive_stock"\)/);
  assert.match(src, /session\.isOwner\) \{ setCan\(\{ loss: true, receive: true \}\)/);
  assert.match(src, /useState\(\{ loss: false, receive: false \}\)/, "faded until known: nothing lights up then goes out");
});

test("each button that changes stock is faded without its own permission", () => {
  const src = read("inventory.sections.tsx");
  for (const [id, need] of Object.entries(NEEDS)) {
    const at = src.indexOf(`data-help="${id}"`);
    assert.ok(at >= 0, `the ${id} button`);
    const disabled = src.slice(at).match(/disabled=\{([^}]*)\}/)?.[1] ?? "";
    assert.match(disabled, new RegExp(`!s\\.can\\.${need}\\b`), `${id} needs ${CODE[need]}`);
  }
});

test("each of those buttons' help says which permission it needs", () => {
  const src = read("inventory.help.ts");
  for (const [id, need] of Object.entries(NEEDS)) {
    const entry = src.match(new RegExp(`\\{ id: "${id}",[^}]*\\}`))?.[0] ?? "";
    assert.match(entry, new RegExp(`"help\\.needs\\.${CODE[need]}"`), `${id}'s help names ${CODE[need]}`);
  }
});
