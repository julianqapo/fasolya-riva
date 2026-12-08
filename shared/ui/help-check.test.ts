// shared/ui/help-check.test.ts — the help-coverage check (ui-instructions.txt section 7; CLAUDE.md section 7). For every
// page (a folder with a <page>.help.ts): every button in its view files carries a data-help id that its help explains;
// every help entry belongs to a button that still exists; a page with collapsible parts or the sidebar lists their
// help too; and every help text exists in all four languages. Finds every page by itself, so a new page is covered
// without editing this file.
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, globSync, readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { findButtons, scan, type FoundTag } from "./help-check.ts";
import { OBVIOUS, helpKeys, installHelp, panelHelp, sidebarHelp, signOutHelp, tableHelp, type PageHelp } from "./help.ts";
import { LANGUAGES } from "./i18n.ts";

const SHARED_WORDS = Object.fromEntries(Object.keys(LANGUAGES).map((l) =>
  [l, JSON.parse(readFileSync(`shared/ui/i18n/${l}.json`, "utf8")) as Record<string, string>]));

const pages = globSync("apps/*/app/**/*.help.ts");

/** The customer app's shared parts and the help ids of the buttons they draw themselves. */
const CUSTOMER_PARTS: Record<string, string[]> = {
  CustomerShell: ["tabs", "brand", "back", "sidebar"], Frame: ["scan", "bell", "alert", "alert-phone"], SearchField: ["search"], PinStar: ["pin"], Failure: ["retry"], PageFailure: ["retry"],
  MenuList: ["dish", "qty", "dish-photo", "note"], SectionChips: ["section"], ChipRow: ["section", "menu-view"], SectionRail: ["section", "menu-view"], ViewSwitch: ["menu-view"], KindSwitch: ["kind"], Cover: ["kind"], OrderCard: ["qty", "note", "place-order", "pick-phone", "pick-address"],
  Amount: ["qty"],   // inside the photos window: its − and +
  OrderBar: ["view-order"], LiveCard: ["order"], LiveCards: ["order"], SeatCard: ["seat"], NowTop: ["seat", "order"], RightNow: ["order", "again"],
};

/** Not moved to window help yet (owner, 2026-12-08: the customer app first, the staff app in the next commit): their
 *  windows' buttons are still explained by the page's "?". */
const NOT_YET = ["apps/staff/", "apps/website/"];
const notYet = (f: string) => NOT_YET.some((p) => f.startsWith(p));

/** The help ids a shared part draws inside the place it is used (outside a window: the page; inside one: that window). */
function partIds(tags: FoundTag[], view: string): string[] {
  const out: string[] = [];
  const has = (re: RegExp) => tags.some((x) => re.test(x.tag));
  if (has(/^Panel$/)) out.push(panelHelp.id);
  if (has(/^(Table|SortPicker|PageEnd)$/)) out.push(tableHelp.id);
  if (has(/^(AppShell|StaffShell)$/)) out.push(sidebarHelp.id, installHelp.id);
  if (has(/^StaffShell$/)) out.push(signOutHelp.id);
  if (view.startsWith("apps/customer/")) for (const [part, ids] of Object.entries(CUSTOMER_PARTS)) if (has(new RegExp(`^${part}$`))) out.push(...ids);
  return out;
}

test("pages with help are found", () => assert.ok(pages.length >= 3));

for (const helpFile of pages) {
  const dir = dirname(helpFile);
  test(`${dir}: every button is explained, in every language`, async () => {
    const mod = await import(pathToFileURL(resolve(helpFile)).href) as Record<string, unknown>;
    const help = Object.values(mod).find((v): v is PageHelp => typeof v === "object" && v !== null && "buttons" in v);
    assert.ok(help, `${helpFile} exports no PageHelp`);
    const ids = new Set(help.buttons.map((b) => b.id));
    assert.equal(ids.size, help.buttons.length, `${helpFile}: a help id is listed twice`);

    const views = globSync("*.tsx", { cwd: dir }).map((f) => `${dir}/${f}`);   // cwd: a [slug] folder's brackets are not a pattern
    const used = new Set<string>();
    for (const view of views) {
      const source = readFileSync(view, "utf8");
      const found = scan(source, view);
      const page = (w: string | null) => w === null || notYet(view);   // a button on the page itself, not in a window
      for (const b of found.buttons.filter((x) => page(x.window))) {
        assert.ok(b.help, `${view}:${b.line} <${b.tag}> has no data-help: add one and its entry in ${helpFile}, or "obvious"`);
        if (b.help === OBVIOUS) continue;   // a plain button: no entry (help.ts: OBVIOUS)
        assert.ok(ids.has(b.help), `${view}:${b.line} <${b.tag}> data-help="${b.help}" is not in ${helpFile}`);
        used.add(b.help);
      }
      for (const id of partIds(found.tags.filter((x) => page(x.window)), view))
        used.add(id), assert.ok(ids.has(id), `${view} uses a shared part that draws "${id}": list it in ${helpFile}`);
      // a Next.js <Link> is a link too: its data-help counts the same as an <a href>'s
      if (view.startsWith("apps/customer/"))
        for (const m of source.matchAll(/<Link\b[^>]*?data-help="([^"]+)"/g)) assert.ok(ids.has(m[1]), `${view}: <Link data-help="${m[1]}"> is not in ${helpFile}`), used.add(m[1]);
    }
    for (const id of ids) assert.ok(used.has(id), `${helpFile}: "${id}" explains a button that no view of this page has`);

    for (const lang of Object.keys(LANGUAGES)) {
      const page = JSON.parse(readFileSync(`${dir}/i18n/${lang}.json`, "utf8")) as Record<string, string>;
      // a customer page also speaks with its frame's words (apps/customer/app/frame.ts: withFrame)
      if (dir.startsWith("apps/customer/")) Object.assign(page, { ...JSON.parse(readFileSync(`apps/customer/app/i18n/${lang}.json`, "utf8")), ...page });
      for (const key of helpKeys(help))
        assert.ok(key in page || key in SHARED_WORDS[lang], `${helpFile}: "${key}" has no ${lang} text (${dir}/i18n/${lang}.json)`);
    }
  });
}

// Help says only what matters (owner, 2026-11-27: "do not overwhelm the user"): the purpose in one line, at most 3 steps,
// at most 2 things good to know, at most 2 steps per button, and every help line short. A longer help is split or cut.
for (const helpFile of pages) {
  const dir = dirname(helpFile);
  test(`${dir}: its help is short (only what matters)`, async () => {
    const mod = await import(pathToFileURL(resolve(helpFile)).href) as Record<string, unknown>;
    const help = Object.values(mod).find((v): v is PageHelp => typeof v === "object" && v !== null && "buttons" in v)!;
    assert.ok(help.steps.length <= 3, `${helpFile}: ${help.steps.length} steps; at most 3`);
    assert.ok(help.notes.length <= 2, `${helpFile}: ${help.notes.length} notes; at most 2`);
    for (const b of help.buttons) assert.ok(b.steps.length <= 2, `${helpFile}: "${b.id}" has ${b.steps.length} steps; at most 2`);
    for (const [name, w] of Object.entries(help.windows ?? {})) {
      assert.ok(w.steps.length <= 2, `${helpFile}: window "${name}" has ${w.steps.length} steps; at most 2`);
      assert.ok(w.notes.length <= 2, `${helpFile}: window "${name}" has ${w.notes.length} notes; at most 2`);
      for (const b of w.buttons) assert.ok(b.steps.length <= 2, `${helpFile}: "${name}" → "${b.id}" has ${b.steps.length} steps; at most 2`);
    }
    const frame = dir.startsWith("apps/customer/") ? JSON.parse(readFileSync("apps/customer/app/i18n/en.json", "utf8")) as Record<string, string> : {};
    const en = { ...SHARED_WORDS.en, ...frame, ...JSON.parse(readFileSync(`${dir}/i18n/en.json`, "utf8")) as Record<string, string> };
    for (const key of helpKeys(help))
      assert.ok((en[key] ?? "").length <= 120, `${helpFile}: "${key}" is ${en[key]?.length} characters; at most 120`);
  });
}

test("the check finds buttons however they are written, and refuses one without help", () => {
  const found = findButtons(`
    <div>
      <Button variant="primary" data-help="send"
        onClick={() => go(x => x)}>Send</Button>
      <button type="button" onClick={close}>×</button>
      <a href="tel:1" data-help={panelHelp.id}>call</a>
      <StatusPill label="New" onClick={next} data-help="status" />
      <input type="file" onChange={pick} data-help="photo" />
      <input type="text" onChange={type} />
      <span>not a button</span>
    </div>`);
  assert.deepEqual(found.map((b) => [b.tag, b.help]),
    [["Button", "send"], ["button", null], ["a", "panel-toggle"], ["StatusPill", "status"], ["input", "photo"]]);
});

// Every window explains itself (owner, 2026-12-08: "one help that explains everything becomes overwhelming"): each <Modal>
// passes help={{ of: X.windows.name, t }}, X imported from a help file; every button inside it, and every button its shared
// parts draw there, is in that window's help; every entry of a window's help belongs to a button in it; its words exist in
// all four languages. Only the help windows themselves (HelpButton.tsx) pass null.
const windowFiles = [...globSync("apps/*/app/**/*.tsx"), ...globSync("shared/ui/components/*.tsx")]
  .filter((f) => !f.endsWith(".test.tsx") && !f.endsWith("HelpButton.tsx") && !notYet(f));

/** The module a name in a .tsx file is imported from (relative, or @fasolya/ui → shared/ui), as a file path. */
function importedFrom(file: string, source: string, name: string): string | null {
  for (const m of source.matchAll(/import\s*(?:type\s*)?\{([^}]*)\}\s*from\s*"([^"]+)"/g)) {
    if (!m[1].split(",").map((x) => x.trim().split(/\s+as\s+/).pop()).includes(name)) continue;
    const spec = m[2].startsWith("@fasolya/ui/") ? `shared/ui/${m[2].slice("@fasolya/ui/".length)}` : m[2].startsWith(".") ? join(dirname(file), m[2]) : null;
    if (!spec) return null;
    for (const f of [spec, `${spec}.ts`, `${spec}.tsx`]) if (existsSync(f) && !f.endsWith("/")) return f;
  }
  return null;
}

test("every window has its own help, and its help explains every button in it", async () => {
  const used = new Map<string, { help: PageHelp; file: string; ids: Set<string> }>();
  for (const view of windowFiles) {
    const source = readFileSync(view, "utf8");
    const found = scan(source, view);
    for (const w of found.windows) {
      const m = w.help?.match(/^\{\s*of:\s*(\w+)\.windows\.(\w+)\s*,\s*t\s*\}$/);
      assert.ok(m, `${view}:${w.line} a window without its own help: pass help={{ of: <page>Help.windows.<name>, t }}`);
      const from = importedFrom(view, source, m[1]);
      assert.ok(from, `${view}:${w.line} ${m[1]} is not imported from a help file`);
      const mod = await import(pathToFileURL(resolve(from)).href) as Record<string, { windows?: Record<string, PageHelp> }>;
      const help = mod[m[1]]?.windows?.[m[2]];
      assert.ok(help, `${view}:${w.line} ${m[1]}.windows.${m[2]} does not exist in ${from}`);
      const key = `${from}#${m[2]}`;
      if (!used.has(key)) used.set(key, { help, file: from, ids: new Set() });
    }
    const keyOf = (win: string) => { const m = win.match(/(\w+)\.windows\.(\w+)/); return m && `${importedFrom(view, source, m[1])}#${m[2]}`; };
    for (const b of found.buttons.filter((x) => x.window !== null)) {
      const k = keyOf(b.window!), w = k ? used.get(k) : undefined;
      assert.ok(w, `${view}:${b.line} <${b.tag}> sits in a window without its own help`);
      assert.ok(b.help, `${view}:${b.line} <${b.tag}> has no data-help`);
      if (b.help === OBVIOUS) continue;
      assert.ok(w.help.buttons.some((e) => e.id === b.help), `${view}:${b.line} <${b.tag}> data-help="${b.help}" is not in ${w.file}'s window ${k}`);
      w.ids.add(b.help);
    }
    const byWindow = new Map<string, FoundTag[]>();
    for (const x of found.tags.filter((x) => x.window !== null)) byWindow.set(x.window!, [...(byWindow.get(x.window!) ?? []), x]);
    for (const [win, tags] of byWindow) {
      const k = keyOf(win), w = k ? used.get(k) : undefined;
      if (!w) continue;
      for (const id of partIds(tags, view)) w.ids.add(id), assert.ok(w.help.buttons.some((e) => e.id === id), `${view}: a shared part in window ${k} draws "${id}": list it in its help`);
    }
  }
  assert.ok(used.size >= 10, "windows with help are found");
  for (const [k, w] of used) {
    for (const e of w.help.buttons) assert.ok(w.ids.has(e.id), `${k}: "${e.id}" explains a button that is not in this window`);
    const dir = dirname(w.file);
    for (const lang of Object.keys(LANGUAGES)) {
      const words: Record<string, string> = { ...SHARED_WORDS[lang] };
      if (dir.startsWith("apps/customer/")) Object.assign(words, JSON.parse(readFileSync(`apps/customer/app/i18n/${lang}.json`, "utf8")));
      if (existsSync(`${dir}/i18n/${lang}.json`)) Object.assign(words, JSON.parse(readFileSync(`${dir}/i18n/${lang}.json`, "utf8")));
      for (const key of helpKeys(w.help)) {
        assert.ok(key in words, `${k}: "${key}" has no ${lang} text`);
        if (lang === "en") assert.ok(words[key].length <= 120, `${k}: "${key}" is ${words[key].length} characters; at most 120`);
      }
    }
    assert.ok(w.help.steps.length <= 2 && w.help.notes.length <= 2, `${k}: at most 2 steps and 2 notes`);
  }
});

// A help window explains; it never shows a "?" (owner, 2026-12-08: "it is describing something, why would it contain a
// question mark"): no "?" button in it (help={null}) and its header icon is the book, never the question mark.
test("help windows carry no question mark", () => {
  const source = readFileSync("shared/ui/components/HelpButton.tsx", "utf8");
  const { windows } = scan(source, "HelpButton.tsx");
  assert.ok(windows.length >= 2, "the help windows are found");
  for (const w of windows) assert.equal(w.help, "null", `HelpButton.tsx:${w.line} a help window passes help={null}: no ? in it`);
  assert.doesNotMatch(source, /<Modal[^\n]*icon=\{CircleHelp\}/, "a help window's icon is the book, not the question mark");
});
