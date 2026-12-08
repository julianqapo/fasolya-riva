// shared/ui/help-check.test.ts — the help-coverage check (ui-instructions.txt section 7; CLAUDE.md section 7). For every
// page (a folder with a <page>.help.ts): every button in its view files carries a data-help id that its help explains;
// every help entry belongs to a button that still exists; a page with collapsible parts or the sidebar lists their
// help too; and every help text exists in all four languages. Finds every page by itself, so a new page is covered
// without editing this file.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { findButtons } from "./help-check.ts";
import { helpKeys, installHelp, panelHelp, sidebarHelp, signOutHelp, tableHelp, type PageHelp } from "./help.ts";
import { LANGUAGES } from "./i18n.ts";

const SHARED_WORDS = Object.fromEntries(Object.keys(LANGUAGES).map((l) =>
  [l, JSON.parse(readFileSync(`shared/ui/i18n/${l}.json`, "utf8")) as Record<string, string>]));

const pages = globSync("apps/*/app/**/*.help.ts");

/** The customer app's shared parts and the help ids of the buttons they draw themselves. */
const CUSTOMER_PARTS: Record<string, string[]> = {
  CustomerShell: ["tabs", "brand", "back", "sidebar"], Frame: ["scan", "bell", "alert", "alert-phone"], SearchField: ["search"], PinStar: ["pin"], Failure: ["retry"], PageFailure: ["retry"],
  MenuList: ["dish", "qty", "dish-photo", "photo-nav", "note", "save-note"], SectionChips: ["section"], ChipRow: ["section", "menu-view"], SectionRail: ["section", "menu-view"], ViewSwitch: ["menu-view"], KindSwitch: ["kind"], Cover: ["kind"], OrderCard: ["qty", "note", "save-note", "place-order",
    "pick-phone", "pick-address", "choose-phone", "choose-address", "order-add-phone", "order-add-address", "pick-city"], AddressFields: ["pick-city"],
  OrderBar: ["view-order"], LiveCard: ["order"], LiveCards: ["order"], SeatCard: ["seat"], NowTop: ["seat", "order"], RightNow: ["order", "again"],
};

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
      for (const b of findButtons(source, view)) {
        assert.ok(b.help, `${view}:${b.line} <${b.tag}> has no data-help: add one and its entry in ${helpFile}`);
        assert.ok(ids.has(b.help), `${view}:${b.line} <${b.tag}> data-help="${b.help}" is not in ${helpFile}`);
        used.add(b.help);
      }
      if (/<Panel\b/.test(source)) used.add(panelHelp.id), assert.ok(ids.has(panelHelp.id), `${view} uses Panel: list panelHelp in ${helpFile}`);
      if (/<(Table|SortPicker|PageEnd)\b/.test(source)) used.add(tableHelp.id), assert.ok(ids.has(tableHelp.id), `${view} uses Table, SortPicker or PageEnd: list tableHelp in ${helpFile}`);
      if (/<(AppShell|StaffShell)\b/.test(source)) used.add(sidebarHelp.id), assert.ok(ids.has(sidebarHelp.id), `${view} uses AppShell: list sidebarHelp in ${helpFile}`);
      // the shell's "Install app" row (shared/ui/install-state.tsx): every page that has the shell explains it
      if (/<(AppShell|StaffShell)\b/.test(source)) used.add(installHelp.id), assert.ok(ids.has(installHelp.id), `${view} uses AppShell: list installHelp in ${helpFile}`);
      if (/<StaffShell\b/.test(source)) used.add(signOutHelp.id), assert.ok(ids.has(signOutHelp.id), `${view} uses StaffShell: list signOutHelp in ${helpFile}`);
      // the customer app's frame and its small shared parts draw their own buttons (apps/customer/app/customer-shell.tsx,
      // ui.tsx): a page using one lists their help (frameHelp, and the part's own id)
      if (view.startsWith("apps/customer/")) {
        for (const [part, partIds] of Object.entries(CUSTOMER_PARTS))
          if (new RegExp(`<${part}\\b`).test(source)) for (const id of partIds) used.add(id), assert.ok(ids.has(id), `${view} uses ${part}: list "${id}" in ${helpFile}`);
        // a Next.js <Link> is a link too: its data-help counts the same as an <a href>'s
        for (const m of source.matchAll(/<Link\b[^>]*?data-help="([^"]+)"/g)) assert.ok(ids.has(m[1]), `${view}: <Link data-help="${m[1]}"> is not in ${helpFile}`), used.add(m[1]);
      }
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
