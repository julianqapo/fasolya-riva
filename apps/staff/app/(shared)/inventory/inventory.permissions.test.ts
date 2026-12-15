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
// cancel_movement: stock_loss; correct_batch, delete_unused_batch, receive_stock and set_low_stock_limit: receive_stock)
const NEEDS: Record<string, "loss" | "receive"> = { "batch-loss": "loss", loss: "loss", "batch-correct": "receive", "batch-remove": "receive", produce: "receive", "low-limit": "receive" };
const CODE = { loss: "stock_loss", receive: "receive_stock" } as const;

// the read itself (once with the page, the owner holding all, faded until known) is the one every staff page uses:
// apps/staff/app/allowed.test.ts
test("the page reads both stock permissions the way every staff page does", () => {
  const src = read("inventory.logic.ts");
  assert.match(src, /const allowed = usePageAllowed\(inventoryHelp\)/);
  assert.match(src, /loss: allowed\.can\("stock_loss"\), receive: allowed\.can\("receive_stock"\)/);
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

// since 2026-12-13 a button's help is only its mark (HELP IS QUESTIONS): the page's "Your login can't" line names it from there
test("each of those buttons' help mark says which permission it needs", () => {
  const src = read("inventory.help.ts");
  for (const [id, need] of Object.entries(NEEDS)) {
    const entry = src.match(new RegExp(`\\{ id: "${id}",[^}]*\\}`))?.[0] ?? "";
    assert.match(entry, new RegExp(`needs: \\[[^\\]]*"${CODE[need]}"`), `${id}'s mark names ${CODE[need]}`);
  }
});
