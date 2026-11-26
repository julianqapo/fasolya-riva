// shared/ui/theme-check.test.ts — every theme of every app is complete, readable and listed (CLAUDE.md section 6,
// Themes: the build check). Finds each apps/<app>/themes/index.ts by itself, so a new app or theme is covered
// without editing this file.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync } from "node:fs";
import { basename } from "node:path";
import { pathToFileURL } from "node:url";
import { TOKEN_NAMES, type ThemeList } from "./theme.ts";
import { contrast, themeProblems } from "./theme-check.ts";

const lists = globSync("apps/*/themes/index.ts");

test("every app with screens has a themes/index.ts", () => {
  assert.ok(lists.includes("apps/staff/themes/index.ts"), "the staff app's themes are found");
});

for (const file of lists) {
  const list: ThemeList = (await import(pathToFileURL(file).href)).default;
  const folder = file.replace(/index\.ts$/, "");

  test(`${file}: every theme passes WCAG AA (text 4.5:1, input borders 3:1)`, () => {
    assert.deepEqual(list.themes.flatMap(themeProblems), []);
  });

  test(`${file}: every theme fills every token with a 6-digit color, and nothing else`, () => {
    for (const t of list.themes) {
      assert.deepEqual(Object.keys(t.tokens).sort(), [...TOKEN_NAMES].sort(), t.id);
      for (const v of Object.values(t.tokens)) assert.match(v, /^#[0-9A-F]{6}$/, `${t.id}: ${v}`);
    }
  });

  test(`${file}: ids are unique, each theme file is listed, the defaults are listed and have the right scheme`, () => {
    const ids = list.themes.map((t) => t.id);
    assert.equal(new Set(ids).size, ids.length, "two themes with one id");
    const files = globSync(`${folder}*.ts`).map((f) => basename(f, ".ts")).filter((f) => f !== "index");
    assert.deepEqual(files.sort(), [...ids].sort(), "a theme file's name is its id, and every file is in index.ts");
    assert.ok(list.themes.includes(list.defaultLight) && list.defaultLight.scheme === "light");
    assert.ok(list.themes.includes(list.defaultDark) && list.defaultDark.scheme === "dark");
  });

  test(`${file}: every theme has its name in en, ar, syr and ku`, () => {
    for (const t of list.themes) for (const lang of ["en", "ar", "syr", "ku"] as const) assert.ok(t.name[lang].trim(), `${t.id} ${lang}`);
  });
}

test("the check refuses a faint theme (it would fail on Amber's original white-on-orange button)", () => {
  assert.ok(contrast("#FFFFFF", "#FF8500") < 4.5);
  assert.ok(Math.abs(contrast("#FFFFFF", "#000000") - 21) < 1e-9);
});
