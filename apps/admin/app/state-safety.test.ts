// apps/admin/app/state-safety.test.ts — regression guards for Admin, Website and Android stale-state fixes:
// paged.ts quiet-vs-keep separation (no skeleton wipe on empty tables, no infinite loading wedge), wake refresh on every
// signed-in Admin page, queued unseen-count refresh & logout reset, FreshCode session-loss cleanup, shared AdminPushProvider,
// Website Download retry & Android start screen cancel/timer safety.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";

const ADMIN = import.meta.dirname;
const ROOT = join(ADMIN, "../../..");
const read = (rel: string) => readFileSync(join(ROOT, rel), "utf8");

test("Admin paged.ts separates quiet from keep, guards loading wedge with pageRef, and guards onMore", () => {
  const src = read("apps/admin/app/paged.ts");
  assert.match(src, /const load = useCallback\(\(k: string, quiet: boolean, keep: number\)/);
  assert.match(src, /if \(!quiet\) \{ pageRef\.current = null; held\.current = \[\];/);
  assert.match(src, /n === asked\.current && \(!quiet \|\| pageRef\.current\?\.key !== k\)/);
  assert.match(src, /keepJoined\(data, held\.current, want\)/);
  assert.match(src, /moreBusy\.current/);
});

test("every signed-in Admin page and AdminShell refreshes on return", () => {
  for (const file of [
    "apps/admin/app/admin-shell.tsx",
    "apps/admin/app/overview/overview.logic.ts",
    "apps/admin/app/businesses/businesses.logic.ts",
    "apps/admin/app/alerts/alerts.logic.ts",
    "apps/admin/app/shop-pcs/shop-pcs.logic.ts",
    "apps/admin/app/errors/errors.logic.ts",
    "apps/admin/app/settings/settings.logic.ts",
  ]) {
    assert.match(read(file), /useOnReturn\(/, `${file} must call useOnReturn`);
  }
});

test("Admin shell queues overlapping refreshUnseen calls and resets unseen on logout", () => {
  const src = read("apps/admin/app/admin-shell.tsx");
  assert.match(src, /if \(asking\) \{ queued = true; return; \}/);
  assert.match(src, /if \(!session\) \{ resetUnseen\(\); return; \}/);
});

test("Admin FreshCode closes when session ends and guards close while busy", () => {
  const src = read("apps/admin/app/fresh-code.tsx");
  assert.match(src, /useSession\(\)/);
  assert.match(src, /if \(session\) return;[\s\S]*w\?\.cancel\(\)/);
  assert.match(src, /if \(busyRef\.current\) return;/);
});

test("Admin push state is shared from a single provider in providers.tsx", () => {
  assert.match(read("apps/admin/app/admin-push.ts"), /export function AdminPushProvider/);
  assert.match(read("apps/admin/app/providers.tsx"), /<AdminPushProvider>/);
});

test("Admin session.tsx guards async reads with asked sequence ref and clears failed on sign-in", () => {
  const src = read("apps/admin/app/session.tsx");
  assert.match(src, /const n = \+\+asked\.current;/);
  assert.match(src, /onChange\(\(s\) => \{ asked\.current\+\+; setFailed\(null\);/);
  assert.match(src, /addEventListener\("online"/);
});

test("Android start screen cancels in-flight find() and clears fade/retry timers", () => {
  const js = read("apps/staff-android/app/src/main/assets/start/start.js");
  const java = read("apps/staff-android/app/src/main/java/com/fasolya/staff/MainActivity.java");
  assert.match(js, /clearTimeout\(fadeTimer\)/);
  assert.match(js, /go\("cancel"\)/);
  assert.match(java, /case "cancel":\s*look\+\+;/);
  assert.match(java, /if \(atStart\(\)\) start\("looking", name\);/);
});

test("every admin_action CHECK constraint action has an i18n label in all four Admin languages", () => {
  const sql = read("sql/tables/admin_action.sql");
  const m = sql.match(/action IN \(([^)]+)\)/);
  assert.ok(m, "admin_action action IN (...) constraint found");
  const actions = [...m[1].matchAll(/'([a-z_]+)'/g)].map((x) => x[1]);
  assert.ok(actions.length >= 7, `expected at least 7 actions, got ${actions.length}`);
  for (const lang of ["en", "ar", "ku", "syr"]) {
    const dict = JSON.parse(read(`apps/admin/app/i18n/${lang}.json`)) as Record<string, string>;
    for (const action of actions) {
      assert.ok(dict[`action.${action}`], `apps/admin/app/i18n/${lang}.json missing action.${action}`);
    }
  }
});
