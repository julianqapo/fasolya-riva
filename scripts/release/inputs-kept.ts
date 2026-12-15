// scripts/release/inputs-kept.ts — going back one version stays safe (CLAUDE.md section 2, Releases and updates, Going
// back): the release workflow refuses a release that removes or renames a function input the version before it sends, or
// adds an input without a default, unless the owner removed it by name (inputs-removed.json, Database rules 1). It compares the input list test (sql_test/attack/11_input_list.sql) with the previous
// release's copy, and reads the defaults from the test database's catalog.
// Why: a shop PC back on the version before still sends its old inputs. Example: 1.9 renames send_order's p_note; a shop
// back on 1.8 still sends p_note, and every "Send" fails.
// Usage: node scripts/release/inputs-kept.ts <previous 11_input_list.sql> <test database url>
import pg from "pg";
import { readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";

/** Each function of the list with its input names, from lines like ('send_order', 'p_request_key:key p_lines:json', …). */
export function parseInputs(text: string): Map<string, string[]> {
  const list = new Map<string, string[]>();
  for (const [, fn, inputs] of text.matchAll(/^\s*\('([a-z0-9_]+)',\s*'([^']*)'/gm)) {
    list.set(fn, inputs.split(/\s+/).filter(Boolean).map((i) => i.split(":")[0]));
  }
  return list;
}

/** What the version before sends that this one no longer takes: a function gone, or an input gone or renamed. */
export function inputsLost(before: Map<string, string[]>, now: Map<string, string[]>): string[] {
  const lost: string[] = [];
  for (const [fn, inputs] of before) {
    const mine = now.get(fn);
    if (!mine) { lost.push(`${fn} (the whole function)`); continue; }
    for (const i of inputs) if (!mine.includes(i)) lost.push(`${fn}.${i}`);
  }
  return lost;
}

/** The inputs the owner removed by name (scripts/release/inputs-removed.json): the one way past inputsLost. */
export function approvedRemovals(text: string): Set<string> {
  const j = JSON.parse(text) as { removed?: Record<string, string> };
  return new Set(Object.keys(j.removed ?? {}));
}

/** The inputs this version adds to a function the version before already had: each needs a default. */
export function inputsAdded(before: Map<string, string[]>, now: Map<string, string[]>): [string, string][] {
  const added: [string, string][] = [];
  for (const [fn, inputs] of now) {
    const old = before.get(fn);
    if (old) for (const i of inputs) if (!old.includes(i)) added.push([fn, i]);
  }
  return added;
}

/** The added inputs with no default in the database (a function this database does not have, e.g. a local-only one on the
 *  cloud build, is checked on the other build: the workflow runs this after each). */
async function withoutDefault(url: string, added: [string, string][]): Promise<string[]> {
  if (!added.length) return [];
  const c = new pg.Client({ connectionString: url });
  await c.connect();
  try {
    const rows = (await c.query(`SELECT p.proname, p.proargnames, p.proargmodes, p.pronargs, p.pronargdefaults
      FROM pg_catalog.pg_proc p JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
      WHERE n.nspname = 'public' AND p.proname = ANY($1)`, [[...new Set(added.map(([fn]) => fn))]])).rows;
    const bad: string[] = [];
    for (const [fn, input] of added) {
      for (const r of rows.filter((r) => r.proname === fn)) {
        const names: string[] = r.proargnames ?? [];
        // the inputs in order (IN, INOUT, VARIADIC); the last pronargdefaults of them have defaults
        const ins = names.filter((_, k) => !r.proargmodes || ["i", "b", "v"].includes(r.proargmodes[k]));
        const at = ins.indexOf(input);
        if (at >= 0 && at < r.pronargs - r.pronargdefaults) bad.push(`${fn}.${input}`);
      }
    }
    return bad;
  } finally { await c.end(); }
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  const [beforeFile, url] = process.argv.slice(2);
  if (!beforeFile || !url) { console.error("Usage: node scripts/release/inputs-kept.ts <previous 11_input_list.sql> <test database url>"); process.exit(2); }
  const before = parseInputs(readFileSync(beforeFile, "utf8"));
  const now = parseInputs(readFileSync(fileURLToPath(new URL("../../sql_test/attack/11_input_list.sql", import.meta.url)), "utf8"));
  if (!before.size || !now.size) { console.error("An input list could not be read: refusing."); process.exit(1); }
  const approved = approvedRemovals(readFileSync(fileURLToPath(new URL("./inputs-removed.json", import.meta.url)), "utf8"));
  const lost = inputsLost(before, now).filter((x) => !approved.has(x));   // removed by the owner's name: let go
  const noDefault = await withoutDefault(url, inputsAdded(before, now));
  if (lost.length) console.error(`Removed or renamed since the last release (a shop PC going back still sends them):\n  ${lost.join("\n  ")}`);
  if (noDefault.length) console.error(`New inputs without a default (the version before does not send them):\n  ${noDefault.join("\n  ")}`);
  if (lost.length || noDefault.length) process.exit(1);
  console.log(`Going back one version stays safe: ${before.size} functions of the last release still take every input.`);
}
