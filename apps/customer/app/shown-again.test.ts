// apps/customer/app/shown-again.test.ts — a page that sends the customer to another site and is shown again as it was left
// works again (shown-again.ts, 2026-12-23). Before: the table page and Account marked themselves busy on Pay, left for the
// provider's page, and stayed busy when the customer came Back without paying, so every button did nothing.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { onShownAgain } from "./shown-again.ts";

const shown = (persisted: unknown) => Object.assign(new Event("pageshow"), { persisted });

test("only a page shown again from memory is told; a first load, a reload and anything else are not; stopping stops it", () => {
  const page = new EventTarget();
  let told = 0;
  const stop = onShownAgain(page, () => { told++; });
  page.dispatchEvent(shown(false));               // a first load or a reload
  page.dispatchEvent(new Event("pageshow"));      // no word on where it came from
  page.dispatchEvent(Object.assign(new Event("pagehide"), { persisted: true }));
  assert.equal(told, 0);
  page.dispatchEvent(shown(true));
  page.dispatchEvent(shown(true));                // Back a second time
  assert.equal(told, 2);
  stop();
  page.dispatchEvent(shown(true));
  assert.equal(told, 2);
});

/** Every non-test source file under the customer app's pages. */
function sources(dir: URL): URL[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const at = new URL(e.name + (e.isDirectory() ? "/" : ""), dir);
    return e.isDirectory() ? sources(at) : /\.tsx?$/.test(e.name) && !/\.test\.tsx?$/.test(e.name) ? [at] : [];
  });
}

test("every page that leaves for another site unmarks itself when it is shown again, and reads its numbers again", () => {
  const leaving = sources(new URL("./", import.meta.url)).filter((f) => readFileSync(f, "utf8").includes("window.location.assign("));
  assert.ok(leaving.length >= 2, "the guard sees the table page and Account");
  for (const f of leaving)
    assert.match(readFileSync(f, "utf8"), /useShownAgain\(useCallback\(\(\) => \{ sending\.current = false; setBusy\(false\); void load\w*\(\); \}, \[load\w*\]\)\);/,
      `${f.pathname}: it leaves for another site, so Back must find it working again (useShownAgain)`);
});
