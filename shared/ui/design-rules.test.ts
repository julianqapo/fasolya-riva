// shared/ui/design-rules.test.ts — the part of CLAUDE.md section 6, STRICT SCREEN RULES, that a test can see, run on
// every commit (npm run check). Style files: colors and shadows only from tokens (rules 7 and 10), logical sides only so
// RTL mirrors (rule 10), no `transition: all` (rule 8: animate only what is meant), no text cut with "…" (rule 14:
// nothing cut, no matter what; it wraps). Page folders: each has its entry,
// logic, three views (rule 1), help (rule 6), styles and the four languages. Text: nothing on screen longer than 140
// characters outside help (rule 13: no walls of text). Finds every file by itself, so a new page or component is covered
// without editing this file. The rest of the list is checked by hand (rule 15).
import { test } from "node:test";
import assert from "node:assert/strict";
import { existsSync, globSync, readFileSync } from "node:fs";
import { basename, dirname } from "node:path";

const styles = globSync(["apps/*/app/**/*.css", "apps/*/*.css", "shared/ui/**/*.css"])
  .filter((f) => !f.includes("node_modules") && !f.includes("/.next/") && !f.includes("/build/"));

/** Each declaration of a style file with its line, comments removed (a comment may name a rule's bad example). */
function declarations(file: string): { line: number; prop: string; value: string }[] {
  const source = readFileSync(file, "utf8").replace(/\/\*[\s\S]*?\*\//g, (c) => c.replace(/[^\n]/g, " "));
  const out: { line: number; prop: string; value: string }[] = [];
  for (const m of source.matchAll(/([a-z-]+)\s*:\s*([^;{}]+)/g)) {
    if (m[1].startsWith("--")) continue; // a token's own definition (base.css builds --elev-N from the theme)
    out.push({ line: source.slice(0, m.index).split("\n").length, prop: m[1], value: m[2].trim() });
  }
  return out;
}

const PHYSICAL = /^(left|right|margin-(left|right)|padding-(left|right)|border-(left|right)(-.*)?|border-(top|bottom)-(left|right)-radius)$/;
const SHADOW_OK = /^(none|var\(--elev-[0-4]\)|0 0 0 2px var\(--accent-primary-tint\))$/;

test("style files are found", () => assert.ok(styles.length >= 10));

for (const file of styles) {
  test(`${file}: tokens only, logical sides, no transition: all, no cut text`, () => {
    for (const d of declarations(file)) {
      const at = `${file}:${d.line} ${d.prop}: ${d.value}`;
      assert.doesNotMatch(d.value, /#[0-9a-fA-F]{3,8}\b|\brgba?\(|\bhsla?\(/, `${at} — a raw color: use a theme token (STRICT SCREEN RULES 10)`);
      assert.doesNotMatch(d.prop, PHYSICAL, `${at} — a physical side: use inline-start / inline-end so RTL mirrors (STRICT SCREEN RULES 10)`);
      if (d.prop === "text-align" || d.prop === "float" || d.prop === "clear")
        assert.doesNotMatch(d.value, /\b(left|right)\b/, `${at} — use start / end (STRICT SCREEN RULES 10)`);
      if (d.prop === "box-shadow")
        for (const part of d.value.split(/,(?![^(]*\))/)) assert.match(part.trim(), SHADOW_OK, `${at} — shadows only var(--elev-1..4) (STRICT SCREEN RULES 7)`);
      if (d.prop === "transition" || d.prop === "transition-property")
        assert.doesNotMatch(d.value, /(^|[\s,])all\b/, `${at} — name what animates, never all (STRICT SCREEN RULES 8)`);
      if (d.prop === "text-overflow" || /line-clamp$/.test(d.prop))
        assert.fail(`${at} — text is never cut: let it wrap or use shorter words (STRICT SCREEN RULES 14)`);
    }
  });
}

// A page is a folder with a page.tsx; the app's root page only forwards to the type's home, so it has no screen, nor has a
// page.tsx that only hands over another page (the website's language addresses, fasolya.com/en/, draw its one page).
const forwards = (d: string) => /^export \{ default \} from "[^"]+";$/.test(readFileSync(`${d}/page.tsx`, "utf8").replace(/^\/\/.*\n/gm, "").trim());
const pages = globSync("apps/*/app/**/page.tsx").map(dirname).filter((d) => !/^apps\/[^/]+\/app$/.test(d) && !forwards(d));

// rule 14 in code too: a style written in a view (style={{ textOverflow }}) may not cut text either
test("no view cuts text with an ellipsis", () => {
  const views = globSync(["apps/*/app/**/*.tsx", "shared/ui/**/*.tsx"]).filter((f) => !f.includes("node_modules") && !f.includes("/.next/"));
  assert.ok(views.length >= 10);
  for (const f of views)
    assert.doesNotMatch(readFileSync(f, "utf8"), /textOverflow|lineClamp|text-overflow/, `${f}: text is never cut: let it wrap (STRICT SCREEN RULES 14)`);
});

test("no icon is squashed by the words beside it (rule 21): the one shared Icon never shrinks", () => {
  assert.match(readFileSync("shared/ui/components/Icon.tsx", "utf8"), /<Glyph [^>]*flexShrink: 0/);
});

test("Reveal and SmoothHeight never shrink in flex columns (rule 22)", () => {
  const src = readFileSync("shared/ui/components/Reveal.tsx", "utf8");
  assert.ok((src.match(/flexShrink: 0/g) ?? []).length >= 2, "Reveal and SmoothHeight wrappers must set flexShrink: 0");
});

test("HelpPanel RTL rule never narrows the phone bottom sheet", () => {
  const css = readFileSync("shared/ui/components/HelpPanel.module.css", "utf8");
  assert.match(css, /\[dir="rtl"\]\s*\.panel:not\(\.sheet\)/, "RTL positioning must exclude .sheet so phone help stays full width");
});

test("no CSS container queries itself (self-querying @container breaks layout)", () => {
  for (const file of styles) {
    const src = readFileSync(file, "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    const containers = new Set<string>();
    for (const m of src.matchAll(/\.([A-Za-z_][\w-]*)\s*\{[^}]*container-type\s*:/g)) containers.add(m[1]);
    if (!containers.size) continue;
    for (const block of src.matchAll(/@container[^{]*\{([\s\S]*?\})\s*\}/g)) {
      for (const name of containers) {
        const selfRule = new RegExp(`(?:^|[},\\s])\\.${name}(?=[\\s{,:])`);
        assert.doesNotMatch(block[1], selfRule, `${file}: @container queries its own container .${name} — wrap it in an outer container`);
      }
    }
  }
});

test("phone/tablet media queries avoid fractional-zoom 767px gap", () => {
  for (const file of styles) {
    const src = readFileSync(file, "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    assert.doesNotMatch(src, /@media[^{]*max-width:\s*767px/, `${file}: use (width < 768px) instead of (max-width: 767px) so fractional zoom never falls in the 767-768px gap`);
  }
});

test("pages are found", () => assert.ok(pages.length >= 3));

for (const dir of pages) {
  test(`${dir}: a whole page (entry, logic, three views, help, styles, four languages)`, () => {
    const name = basename(dir);
    const needed = [`${name}.logic.ts`, `${name}.view.desktop.tsx`, `${name}.view.tablet.tsx`, `${name}.view.phone.tsx`,
      `${name}.help.ts`, `${name}.module.css`, "i18n/en.json", "i18n/ar.json", "i18n/syr.json", "i18n/ku.json"];
    for (const f of needed) assert.ok(existsSync(`${dir}/${f}`), `${dir} has no ${f} (CLAUDE.md section 1, every page; STRICT SCREEN RULES 1)`);
  });
}

// Rule 13, NO WALLS OF TEXT: a word list's text outside help (help.* opens in the help window, where longer steps are
// read on purpose) stays short. Why 140: about two lines in a card; the base-currency reason was 640 characters.
const WALL = 140;
const wordFiles = globSync(["apps/*/app/**/i18n/*.json", "shared/ui/i18n/*.json"]).filter((f) => !f.includes("node_modules"));

test("word lists are found", () => assert.ok(wordFiles.length >= 8));

for (const file of wordFiles) {
  test(`${file}: no wall of text on screen`, () => {
    for (const [key, text] of Object.entries(JSON.parse(readFileSync(file, "utf8")) as Record<string, string>)) {
      if (key.startsWith("help.")) continue;
      assert.ok(text.length <= WALL, `${file} "${key}" is ${text.length} characters — split it into short lines (STRICT SCREEN RULES 13)`);
    }
  });
}

// HELP AT THE END OF THE TOP BAR (CLAUDE.md section 7): the shell draws the page's "?" (headerActions) as the last thing
// in its top bar, and the top bar sits outside the part that slides when the page changes, so the "?" never moves with
// an animation and never floats over the page (owner, 2026-11-27).
test("the help button sits at the end of the shell's top bar, outside the sliding page", () => {
  const shell = readFileSync("shared/ui/components/AppShell.tsx", "utf8");
  const open = "<header ref={barRef} className={styles.topBar}>";
  const bar = shell.slice(shell.indexOf(open), shell.indexOf("</header>", shell.indexOf(open)));
  // the page's tools may sit at the end, just before the "?" (bandEnd: Floor, Kitchen and Bill as designed); the "?" stays
  // last. On a narrow bar the tools take a row of their own (toolsRow, owner 2026-12-06), so the "?" stays on the title's line
  assert.ok(shell.includes(open), "the top bar is the shell's measured header");
  assert.match(bar, /<span className=\{styles\.spacer\} \/>\s*(\{band && bandEnd && <div className=\{`\$\{styles\.tools\} \$\{toolsRow \? styles\.toolsRow : ""\}`\}>\{band\}<\/div>\}\s*)?\{headerActions\}\s*$/,
    "the top bar must end with {headerActions}");
  const help = readFileSync("shared/ui/components/HelpButton.tsx", "utf8");
  assert.doesNotMatch(help, /createPortal|position:\s*fixed/, "the ? is drawn in place, not floated");
  assert.doesNotMatch(readFileSync("shared/ui/components/Help.module.css", "utf8"), /position:\s*fixed/, "the ? never floats over the page");
});

// rule 17, WORD-WIDE BUTTONS: a window's buttons are as wide as their words (the phone's sheet too: owner, 2026-12-07), and the
// number pad keeps its compact size; held once in the shared Modal and AmountPad, so a page class can never stretch them
test("window buttons are word-wide and the number pad is compact", () => {
  const modal = readFileSync("shared/ui/components/Modal.module.css", "utf8");
  assert.match(modal, /\.footer button \{ flex: 0 0 auto; width: auto; \}/, "Modal footer buttons must stay as wide as their words");
  assert.doesNotMatch(modal, /\.sheet \.footer button \{[^}]*flex: 1/, "the phone's sheet never stretches its buttons across its width");
  assert.match(modal, /\.wide \{ width: min\(760px, 100%\); \}/, "a wide window is at most 760px");
  const pad = readFileSync("shared/ui/components/AmountPad.module.css", "utf8");
  assert.match(pad, /\.pad \{[^}]*width: min\(100%, 264px\)/, "the number pad is at most 264px wide");
  assert.match(pad, /\.key \{ height: 40px;/, "a pad key is 40px high (48px for touch)");
  const button = readFileSync("shared/ui/components/Button.module.css", "utf8");
  assert.match(button, /min-height: 34px;/, "a button is 34px high on a large screen");
  for (const f of globSync("apps/*/app/**/*.tsx")) {
    const src = readFileSync(f, "utf8");
    for (const m of src.matchAll(/<Modal[\s\S]*?footer=\{([\s\S]*?)\}>\s*\n/g)) {
      assert.doesNotMatch(m[1], /styles\.grow/, `${f}: a window's button must not be stretched (STRICT SCREEN RULES 17)`);
    }
  }
});

// Page buttons too (owner, 2026-11-27, repeated): a class put on a <Button> in a page may never stretch it, and no
// page style may stretch every child of a row of buttons.
test("page buttons are word-wide", () => {
  const stretch = /(^|[;{\s])(flex: 1\b|flex: 1 1|flex-grow: [1-9]|width: 100%|inline-size: 100%|justify-self: stretch|align-self: stretch)/;
  for (const f of globSync("apps/*/app/**/*.sections.tsx").concat(globSync("apps/*/app/**/*.view.*.tsx"))) {
    const src = readFileSync(f, "utf8");
    const css = readFileSync(f.replace(/\.(sections|view\.\w+)\.tsx$/, ".module.css"), "utf8");
    for (const m of src.matchAll(/<Button\b[^>]*?className=\{([^}]*)\}/g)) {
      for (const c of m[1].matchAll(/styles\.(\w+)/g)) {
        for (const rule of css.matchAll(new RegExp(`\\.${c[1]}\\b[^{,]*\\{([^}]*)\\}`, "g"))) {
          assert.doesNotMatch(rule[1], stretch, `${f}: .${c[1]} stretches a button (STRICT SCREEN RULES 17)`);
        }
      }
    }
    assert.doesNotMatch(css, /> \* \{ flex: 1/, `${f}: a row may not stretch every child (STRICT SCREEN RULES 17)`);
    // a row of buttons (…Bar, …Actions, acts, answer, tools) never shares its width out in grid columns
    assert.doesNotMatch(css, /^\.(\w*(Bar|bar|Actions|actions)|acts|answer|tools) \{[^}]*grid-template-columns:[^;}]*fr\b/m,
      `${f}: a row of buttons may not stretch them in grid columns (STRICT SCREEN RULES 17)`);
  }
  // a lone button under a centred form is centred (owner, 2026-11-28): each app's login submit
  for (const f of ["apps/staff/app/login/login.module.css", "apps/customer/app/login/login.module.css"])
    assert.match(readFileSync(f, "utf8"), /\.submit \{ justify-self: center; \}/, `${f}: the login's lone button is centred (STRICT SCREEN RULES 17)`);
  const shell = readFileSync("shared/ui/components/AppShell.module.css", "utf8");
  assert.match(shell, /\.actionBar > :not\(button\) \{ flex: 1; \}/, "the phone action bar never stretches a button");
});

// STRICT SCREEN RULES 18 (owner, 2026-11-27): every table is the shared Table, which sorts by its headings with an arrow,
// loads 50 at a time and says how many are loaded of how many (its props make sort and paging required).
test("every table is the shared Table", () => {
  for (const f of globSync("apps/*/app/**/*.tsx")) {
    assert.doesNotMatch(readFileSync(f, "utf8"), /<table\b/, `${f}: draw a table with the shared Table, never <table> (STRICT SCREEN RULES 18)`);
  }
  const table = readFileSync("shared/ui/components/Table.tsx", "utf8");
  assert.match(table, /sort: Sort; onSort: \(next: Sort\) => void; paging: Paging;/, "the shared Table takes its sort and its paging, never optional");
});

// Right to left, letter spacing pulls joined Arabic, Syriac and Kurdish letters apart; base.css turns it off for the whole
// app in one rule, over every page's own value (59 places set one). Removed, every heading and total breaks its words.
test("base.css: no letter spacing on a right-to-left screen", () => {
  const base = readFileSync("shared/ui/base.css", "utf8");
  assert.match(base, /:dir\(rtl\)[^{]*\{\s*letter-spacing:\s*0 !important;\s*\}/,
    "base.css must set letter-spacing: 0 !important on every right-to-left element");
});

// Bold (ui-instructions.txt section 1, owner 2026-12-06): 700 only for titles and totals of 17px or more, never 800 or 900.
// Why: bold small text everywhere shouts, so the title and the total stop leading. The two apps and the shared parts only:
// the product website (apps/website) sets large display headlines of its own.
for (const file of styles.filter((f) => !f.startsWith("apps/website/"))) {
  test(`${file}: bold only on titles and totals of 17px or more`, () => {
    const source = readFileSync(file, "utf8").replace(/\/\*[\s\S]*?\*\//g, "");
    for (const m of source.matchAll(/([^{}]*)\{([^{}]*)\}/g)) {
      const body = m[2];
      const weight = body.match(/font-weight:\s*(\d00)\b/)?.[1] ?? body.match(/font:\s*(\d00)\s/)?.[1];
      if (!weight || +weight < 700) continue;
      const size = body.match(/font-size:\s*([^;}]+)/)?.[1] ?? body.match(/font:\s*\d00\s+([^\s;}/]+)/)?.[1] ?? "";
      const px = Math.max(0, ...[...size.matchAll(/([\d.]+)px/g)].map((x) => +x[1]));
      const at = `${file}: ${m[1].trim().split("\n").pop()} font-weight ${weight}`;
      assert.ok(+weight <= 700, `${at} — never heavier than 700`);
      assert.ok(px >= 17, `${at} — 700 is for titles and totals of 17px or more; smaller text is 600`);
    }
  });
}

// Spacing on the 4px grid (ui-instructions.txt section 1, owner 2026-12-06): gaps, paddings, margins and insets are
// multiples of 4px; 1-2px nudges are allowed. Why: 6, 10 and 14 beside 8, 12 and 16 broke the rhythm, so rows and titles
// stopped lining up (the Bill's rows at 14px under titles at 16px). The product website keeps its own.
for (const file of styles.filter((f) => !f.startsWith("apps/website/"))) {
  test(`${file}: spacing on the 4px grid`, () => {
    for (const d of declarations(file)) {
      if (!/^((padding|margin|inset|scroll-padding|scroll-margin)(-[a-z-]+)?|gap|row-gap|column-gap)$/.test(d.prop)) continue;
      for (const m of d.value.matchAll(/(?<![\d.\w])-?(\d+)px/g)) {
        const n = +m[1];
        assert.ok(n <= 2 || n % 4 === 0, `${file}:${d.line} ${d.prop}: ${d.value} — ${n}px is off the 4px grid (4, 8, 12, 16…)`);
      }
    }
  });
}

// A segmented switch is one choice (owner, 2026-12-06): its strip is a radiogroup and each option a radio with
// aria-checked, never separate toggle buttons. Why: the login's Light / Dark / Automatic was read out as three
// unrelated buttons, so a screen reader user could not tell they pick one of three.
test("every segmented switch is one radio group", () => {
  const views = globSync(["apps/*/app/**/*.tsx", "shared/ui/**/*.tsx"]).filter((f) => !f.includes("/out/") && !f.includes(".next"));
  for (const file of views) {
    const source = readFileSync(file, "utf8");
    if (/\.segment\}/.test(source)) assert.match(source, /\.segment\} role="radiogroup"/, `${file}: the segment strip needs role="radiogroup"`);
    for (const line of source.split("\n").filter((l) => l.includes(".segmentOption}")))
      assert.ok(line.includes('role="radio"') && line.includes("aria-checked=") && !line.includes("aria-pressed"), `${file}: ${line.trim()}`);
  }
});

// Light-theme visibility & live direction/resize guards (2026-12-28):
// 1. Skeletons default to --bg-canvas so they stay visible on white Light-theme --bg-surface/--bg-card backgrounds;
//    containers whose own background is --bg-canvas (like Admin Overview's count tiles) override --skeleton-fill.
test("Skeleton stays visible on Light surfaces and on canvas count tiles", () => {
  const skel = readFileSync("shared/ui/components/Skeleton.module.css", "utf8");
  assert.match(skel, /background:\s*var\(--skeleton-fill,\s*var\(--bg-canvas\)\)/,
    "Skeleton.module.css must default to var(--bg-canvas) so Light-theme placeholders are visible on --bg-surface cards");
  const overview = readFileSync("apps/admin/app/overview/overview.module.css", "utf8");
  assert.match(overview, /\.number\s*\{[^}]*--skeleton-fill:\s*var\(--bg-surface\)/,
    "Admin overview .number sits on --bg-canvas and must override --skeleton-fill to var(--bg-surface)");
});

// 2. SearchField .wide must keep a visible border so it never blends invisibly into Light --bg-surface containers.
test("SearchField .wide keeps a visible hairline border", () => {
  const sf = readFileSync("shared/ui/components/SearchField.module.css", "utf8");
  assert.match(sf, /\.wide\s*\{[^}]*border:\s*1px solid var\(--border-hairline\)/,
    "SearchField.module.css .wide must declare a 1px solid var(--border-hairline) border");
});

// 3. TileStrip uses strip-local coordinates (no global viewport layoutId) and Choice guards layoutId with layoutDependency,
//    both observing ResizeObserver and <html dir> flips so the orange active pill never detaches or sticks on a stale offset.
test("TileStrip anchors locally and Choice guards segmented layoutId on direction flip and resize", () => {
  const tileStrip = readFileSync("shared/ui/components/TileStrip.tsx", "utf8");
  assert.doesNotMatch(tileStrip, /\blayoutId=/, "TileStrip.tsx must position its active pill locally inside .strip (never viewport layoutId)");
  assert.match(tileStrip, /offsetLeft/, "TileStrip.tsx must measure active tab offsetLeft relative to .strip");
  const choice = readFileSync("shared/ui/components/Choice.tsx", "utf8");
  assert.match(choice, /layoutDependency=\{value\}/, "Choice.tsx must pass layoutDependency={value} so unrelated re-renders do not detach the pill");
  for (const [file, src] of [["shared/ui/components/TileStrip.tsx", tileStrip], ["shared/ui/components/Choice.tsx", choice]]) {
    assert.match(src, /ResizeObserver/, `${file} must observe strip width changes so wrapped indicators re-anchor`);
    assert.match(src, /attributeFilter:\s*\["dir"\]/, `${file} must observe <html dir> flips so indicators re-anchor on LTR/RTL switch`);
  }
});

test("Floor filter empty states exist in all four languages", () => {
  for (const lang of ["en", "ar", "ku", "syr"]) {
    const words = JSON.parse(readFileSync(`apps/staff/app/(restaurant)/floor/i18n/${lang}.json`, "utf8")) as Record<string, string>;
    for (const filter of ["all", "busy", "free", "bill"]) {
      assert.ok(words[`empty.${filter}`]?.trim(), `floor/i18n/${lang}.json is missing empty.${filter}`);
    }
  }
});

// Round 3 responsive cliff & portal guards (2026-12-28):
// 4. Shells and portaled overlays must stamp data-layout so phone/tablet touch CSS matches across every view and portal.
test("AppShell, HelpPanel, Modal and Notifications pass data-layout onto their roots", () => {
  for (const file of ["shared/ui/components/AppShell.tsx", "shared/ui/components/HelpPanel.tsx", "shared/ui/components/Modal.tsx", "shared/ui/components/Notifications.tsx"]) {
    const src = readFileSync(file, "utf8");
    assert.match(src, /data-layout=\{layout\}/, `${file} must set data-layout={layout} on its container`);
  }
});

test("Shop-PC blocking recovery veils sit above Modal and HelpPanel", () => {
  const z = (f: string) => Number(readFileSync(f, "utf8").match(/z-index:\s*(\d+)/)?.[1]);
  const helpZ = z("shared/ui/components/HelpPanel.module.css");
  const offZ = z("shared/ui/components/AppStatus.module.css");
  for (const veil of ["apps/staff/app/shop-pc-emergency.module.css", "apps/staff/app/shop-pc-unsent.module.css", "apps/staff/app/shop-pc-move.module.css"]) {
    const vz = z(veil);
    assert.ok(vz > helpZ && vz < offZ, `${veil} z-index (${vz}) must sit between HelpPanel (${helpZ}) and OfflineScreen (${offZ})`);
  }
});

// 5. Table .wrap queries its own width so split-pane desktop tables at 1200px wrap descriptive cells instead of overflowing.
test("Table adapts cell padding and wrapping inside narrow containers", () => {
  const css = readFileSync("shared/ui/components/Table.module.css", "utf8");
  assert.match(css, /\.wrap\s*\{[^}]*container-type:\s*inline-size/, "Table.module.css .wrap must be an inline-size container");
  assert.match(css, /@container\s*\(max-width:\s*720px\)/, "Table.module.css must wrap non-numeric cells inside narrow <= 720px panes");
});

// 6. Active segmented Choice count pills keep contrast (not orange-on-orange), and QrCode scales with dvh on landscape phones.
test("Choice active count badge keeps contrast and QrCode caps height in dvh", () => {
  const choice = readFileSync("shared/ui/components/Choice.module.css", "utf8");
  assert.match(choice, /\.on\s+\.count\s*\{[^}]*background:\s*var\(--on-accent-primary\)/,
    "Choice.module.css must invert .on .count so the badge stays visible on the orange active tab");
  const qr = readFileSync("shared/ui/components/QrCode.module.css", "utf8");
  assert.match(qr, /max-height:\s*44dvh/, "QrCode.module.css must cap QR height in dvh so landscape phone modals remain scannable");
});

test("Round 4 UX polish guards: dark modal footer, global focus-visible, Reveal rest overflow, Settings/Account ultrawide bounds, Customer sidebar single divider", () => {
  const base = readFileSync("shared/ui/base.css", "utf8");
  assert.match(base, /html\[data-theme="dark"\][^{]*\{[^}]*--window-footer:\s*var\(--bg-surface\)/,
    "base.css must set --window-footer to --bg-surface in dark theme so Staff modal/sheet footers stay grounded");
  assert.match(base, /:focus-visible\s*\{[^}]*outline:\s*2px solid var\(--accent-primary\)/,
    "base.css must provide a baseline keyboard focus-visible ring");

  const reveal = readFileSync("shared/ui/components/Reveal.tsx", "utf8");
  assert.match(reveal, /overflow:\s*settled \? "visible" : "hidden"/,
    "Reveal.tsx must relax overflow to visible once settled open so inner focus rings and shadows never clip");

  const settingsCss = readFileSync("apps/staff/app/(shared)/settings/settings.module.css", "utf8");
  assert.match(settingsCss, /\.cards\s*\{[^}]*align-items:\s*stretch/, "Settings cards must stretch to equal row heights");
  assert.match(settingsCss, /\.cards\s*\{[^}]*max-width:\s*1120px/, "Settings cards must cap ultrawide line length");

  const accountCss = readFileSync("apps/customer/app/account/account.module.css", "utf8");
  assert.match(accountCss, /@container \(min-width: 1040px\)\s*\{[^}]*max-width:\s*1312px/,
    "Customer Account 3-column grid must cap ultrawide stretch");

  const customerShell = readFileSync("apps/customer/app/customer-shell.tsx", "utf8");
  assert.match(customerShell, /<Reveal show=\{!!install\?\.available\}[^>]*>\s*<div className=\{styles\.sacts\}>/,
    "Customer sidebar .sacts must sit inside Reveal so no double divider shows when Install app is hidden");

  const reportsCss = readFileSync("apps/staff/app/(shared)/reports/reports.module.css", "utf8");
  assert.match(reportsCss, /@container \(min-width: 920px\)\s*\{\s*\.cards\s*\{\s*grid-template-columns:\s*repeat\(4,/,
    "Reports cards must use balanced 2x2 / 4x1 grid without a 3+1 orphan at tablet widths");
});

test("Global error screens declare mobile viewport, Admin tools scope SearchField only, Website clips slide overflow, Android buttons wrap", () => {
  for (const ge of ["apps/staff/app/global-error.tsx", "apps/customer/app/global-error.tsx", "apps/admin/app/global-error.tsx"]) {
    assert.match(readFileSync(ge, "utf8"), /<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover"/,
      `${ge} must include mobile viewport meta`);
  }
  for (const css of ["apps/admin/app/businesses/businesses.module.css", "apps/admin/app/errors/errors.module.css", "apps/admin/app/shop-pcs/shop-pcs.module.css"]) {
    const src = readFileSync(css, "utf8");
    assert.doesNotMatch(src, /\.tools > label\s*\{/, `${css} must scope flex to SearchField (:has(input)) so ChipSelect stays natural width`);
    assert.match(src, /\.tools > label:has\(input\)/, `${css} must flex SearchField`);
  }
  assert.match(readFileSync("apps/website/app/restaurant/restaurant.module.css", "utf8"), /\.shell,\s*\.pshell\s*\{[^}]*overflow-x:\s*clip/,
    "Website shell must clip horizontal slide animations without breaking sticky headers");
  assert.match(readFileSync("apps/staff-android/app/src/main/assets/start/start.css", "utf8"), /\.button\s*\{[^}]*min-block-size:\s*36px/,
    "Android start buttons must grow vertically when Kurdish or large-font labels wrap");
});
