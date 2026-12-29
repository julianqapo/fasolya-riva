// apps/customer/app/layout-guard.test.ts — guards for faults the owner found by eye (2026-12-01), so a new
// page cannot bring them back:
//   1. a card inside a scrolling list shrank instead of the list scrolling (Account's profile card was a thin strip on a
//      375×667 phone): the shared list keeps its children's height;
//   2. an error that appears after a button press popped in at once (NOTHING POPS IN): every error line slides in;
//   3. a window's stacked fields touched (STRICT SCREEN RULES 19): a window with two or more fields lays them out in .form.
import { test } from "node:test";
import assert from "node:assert/strict";
import { globSync, readFileSync } from "node:fs";

const views = globSync("apps/customer/app/**/*.tsx").map((f) => ({ f, src: readFileSync(f, "utf8") }));

test("a scrolling list never shrinks the cards inside it", () => {
  const css = readFileSync("apps/customer/app/ui.module.css", "utf8");
  assert.match(css, /\.list > \* \{ flex-shrink: 0; \}/, "ui.module.css must keep .list > * { flex-shrink: 0 }");
  assert.match(css, /^\.inset \{[^}]*flex-shrink: 0;/m, "nor a card in the page's column: .inset keeps flex-shrink: 0");
});

test("no error line pops in: each one is inside a Reveal", () => {
  const popping = views.flatMap(({ f, src }) => [...src.matchAll(/\{?[\w.!?]+ && <p className=\{ui\.err\}/g)].map((m) => `${f}: ${m[0]}`));
  assert.deepEqual(popping, [], "wrap the error in <Reveal show={…}>");
});

test("a window with two or more fields spaces them with .form", () => {
  const crowded: string[] = [];
  for (const { f, src } of views) {
    for (const m of src.matchAll(/<Modal\b[\s\S]*?<\/Modal>/g)) {
      const body = m[0];
      if ((body.match(/<Input\b/g) ?? []).length >= 2 && !body.includes("ui.form")) crowded.push(`${f}: ${body.slice(0, 60)}`);
    }
  }
  assert.deepEqual(crowded, [], "put the window's fields in <div className={ui.form}>");
});

// 4. (2026-12-01) a refusal is never shown as a raw key: a bell card answered twice ("You already answered this debt" on
//    the laptop, then Confirm on the phone) toasted "error.DEBT_ALREADY_ANSWERED". Every error goes through its page's
//    KNOWN list, whose words the error-messages test checks; an unforeseen code becomes UNKNOWN (CLEAR ERRORS).
test("a refusal is shown through a KNOWN list, never as a raw error key", () => {
  const raw = globSync("apps/customer/app/**/*.{ts,tsx}").filter((f) => !f.endsWith(".test.ts"))
    .flatMap((f) => [...readFileSync(f, "utf8").matchAll(/`error\.\$\{(errorCode|e\b|err)[^`]*`/g)].map((m) => `${f}: ${m[0]}`));
  assert.deepEqual(raw, [], "map the code through the page's KNOWN list (…ErrorKey)");
});

// 5. (2026-12-04) never a blank page (STRICT SCREEN RULES 23): a menu being read showed nothing, a place with no dishes yet
//    stayed blank for ever, and a scanned table's page was white until the place was read (up to 10 seconds on a slow phone).
test("a menu being read, a menu with no dishes and a place being checked each show something", () => {
  const menu = readFileSync("apps/customer/app/menu-parts.tsx", "utf8");
  const list = menu.slice(menu.indexOf("export function MenuList"), menu.indexOf("const shown ="));
  assert.match(list, /if \(!o\.menuRead\) return o\.loadError \? <PageFailure[^\n]* : <Loading /);
  assert.match(list, /if \(!o\.dishes\.length\) return <Empty /);
  assert.match(readFileSync("apps/customer/app/order.logic.ts", "utf8"), /setDishes\(ds\); setMenuRead\(true\);/);
  const layouts = globSync("apps/customer/app/**/layout.tsx");
  assert.ok(layouts.length >= 3);
  assert.deepEqual(layouts.filter((f) => /: null;|return null/.test(readFileSync(f, "utf8"))), [], "a layout shows <Splash /> while it checks");
});

// 6. (2026-12-04) a place whose paid time ended refuses every new join, order, wish and chat request (SUBSCRIPTION RULE). The
//    customer read "Something went wrong. Try again", which never helps, or would read the staff's words about Settings.
test("every page that starts something new at a place has the customer's own words for an unpaid one", () => {
  const starts = globSync("apps/customer/app/**/*.logic.ts").filter((f) => /\.(checkout|join|makeWish|askToChat)\(/.test(readFileSync(f, "utf8")));
  assert.equal(starts.length, 3, "ordering, joining a table, the table page");
  assert.deepEqual(starts.filter((f) => !/const KNOWN = \[[^\]]*"SUBSCRIPTION_EXPIRED"/.test(readFileSync(f, "utf8"))), []);
  for (const lang of ["en", "ar", "syr", "ku"]) {
    const mine = JSON.parse(readFileSync(`apps/customer/app/i18n/${lang}.json`, "utf8"))["error.SUBSCRIPTION_EXPIRED"];
    assert.ok(mine && mine !== JSON.parse(readFileSync(`shared/ui/i18n/${lang}.json`, "utf8"))["error.SUBSCRIPTION_EXPIRED"], lang);
  }
});

// the menu's two views (owner, 2026-12-07): every menu offers list and cards, cards fit as many in a row as the space
// allows, and the first view follows the photos. Why a guard: a new page that shows a menu without the switch would
// leave its customers on one view only.
test("every menu has the list / cards switch, and cards fill the row", () => {
  const css = readFileSync("apps/customer/app/menu.module.css", "utf8");
  assert.match(css, /\.cardGrid \{[^}]*repeat\(auto-fill, minmax\(min\(100%, 160px\), 1fr\)\)/, "cards: auto-fill, at least 160px each");
  const parts = readFileSync("apps/customer/app/menu-parts.tsx", "utf8");
  assert.match(parts, /export function SectionRail[\s\S]*?<ViewSwitch /, "the large screens' sections start with the switch");
  assert.match(parts, /export function ChipRow[\s\S]*?<ViewSwitch /, "the phone's chips end with the switch");
  for (const { f, src } of views) if (/<SectionChips /.test(src) && !f.endsWith("menu-parts.tsx")) assert.fail(`${f}: use ChipRow, which carries the switch`);
  const logic = readFileSync("apps/customer/app/order.logic.ts", "utf8");
  assert.match(logic, /filter\(\(d\) => d\.photos\.length > 0\)\.length \* 2 >= dishes\.length \? "cards" : "rows"/, "first view: cards when at least half have a photo");
});

// a dish's amount and photos (owner, 2026-12-07): − beside + on every dish, every photo loaded for the slider, the big view
// in the shared window, and the menu's switches sliding instead of jumping. Why a guard: a row or card drawn again without
// the − would leave a customer unable to take a second burger back from the menu.
test("every dish has − and +, all its photos, and the big view; switching slides", () => {
  const parts = readFileSync("apps/customer/app/menu-parts.tsx", "utf8");
  const amount = parts.slice(parts.indexOf("function Amount"), parts.indexOf("export function MenuList"));
  assert.match(amount, /onClick=\{\(\) => o\.remove\(id\)\}>−/, "the amount has its −");
  assert.equal((parts.match(/<Amount /g) ?? []).length, 3, "on a card, on a row and in the big view's footer");
  assert.match(parts, /<AnimatePresence initial=\{false\} mode="wait">\s*<m\.div key=\{`\$\{o\.view\}:\$\{o\.section\}`\}/, "list / cards and the section slide in");
  assert.match(parts, /<Modal open=\{!!o\.viewer\}/, "the big view is the shared Modal (PhotoWindow)");
  const logic = readFileSync("apps/customer/app/order.logic.ts", "utf8");
  assert.match(logic, /svc\.photos\(ds\.flatMap\(\(d\) => d\.photos\)\)/, "every photo of a dish is loaded, not only the first");
});

// a dish's note on the menu (owner, 2026-12-07): once the dish is in the order, a note icon pops in just before its − and +,
// on a row and on a card, and opens its own window, so View order is only a last look. Why a guard: a row or card drawn again without
// it would send the customer back to the order to say "no onions"; two windows open at once would stack on a large screen.
test("every dish in the order has its note on the menu, in one window", () => {
  const parts = readFileSync("apps/customer/app/menu-parts.tsx", "utf8");
  assert.equal((parts.match(/<DishNote /g) ?? []).length, 2, "on a row and on a card");
  const note = parts.slice(parts.indexOf("function DishNote"), parts.indexOf("export function MenuList"));
  assert.match(note, /const show = !!o\.place\?\.takesOrders && \(o\.basket\[id\] \?\? 0\) > 0;/, "only once the dish is in the order");
  assert.match(parts, /<DishNote t=\{t\} o=\{o\} id=\{d\.id\} name=\{name\} \/><Amount /, "right before − and +, never on a line of its own");
  assert.match(note, /o\.openNote\(id, "menu"\)/, "opened from the menu");
  assert.match(parts, /<NoteWindow t=\{t\} lang=\{lang\} o=\{o\} from="menu" \/>/, "the menu draws its own window");
  assert.match(parts, /<Modal open=\{!!d && o\.noteFrom === from\}/, "only the window it was opened from opens");
});

// the sections slide and the note saves inside its field (owner, 2026-12-07). Why a guard: a chip drawn again with its own
// orange would jump between sections; Save put back in a footer band would bring back the long button under one field.
test("the chosen section slides; the note's Save sits inside its field", () => {
  const parts = readFileSync("apps/customer/app/menu-parts.tsx", "utf8");
  assert.equal((parts.match(/<SlideMark /g) ?? []).length, 3, "the phone's chips, the rail's All and each rail section");
  assert.match(parts, /<m\.span layoutId=\{id\}/, "the mark glides to the next one chosen");
  const note = parts.slice(parts.indexOf("function NoteWindow"), parts.indexOf("export function OrderBar"));
  assert.doesNotMatch(note, /footer=/, "no footer band under the one field");
  assert.match(note, /end=\{<Button touch variant="primary" data-help="obvious"/, "Save inside the field");
  assert.match(readFileSync("shared/ui/components/Choice.tsx", "utf8"), /layoutId=\{thumb\}/, "the segmented switch slides too");
  // the button beside the text area in one box, never laid over it: English typed in Arabic ran under Save (2026-12-07)
  assert.match(readFileSync("shared/ui/components/Input.module.css", "utf8"), /\.withEnd \{ display: flex;/, "text area and button side by side");
  assert.doesNotMatch(readFileSync("shared/ui/components/Input.tsx", "utf8"), /paddingInlineEnd/, "no room kept on one side only");
});

test("safe-area inset overrides only match when OfflineStrap precedes the header, height breakpoints align at 640px, and OrderBar raises toasts", () => {
  for (const cssFile of ["apps/customer/app/customer-shell.module.css", "apps/customer/app/login/login.module.css"]) {
    const css = readFileSync(cssFile, "utf8");
    assert.doesNotMatch(css, /:has\(> :first-child:not\(\[aria-hidden="true"\]\)\)/,
      `${cssFile} must use adjacent-sibling selectors instead of :has(> :first-child:not([aria-hidden="true"]))`);
  }
  for (const cssFile of ["apps/customer/app/customer-shell.module.css", "apps/customer/app/ui.module.css"]) {
    assert.doesNotMatch(readFileSync(cssFile, "utf8"), /@media \(max-height: 560px\)/,
      `${cssFile} must align short-viewport outer/inner scroll relaxation at 640px`);
  }
  const menuParts = readFileSync("apps/customer/app/menu-parts.tsx", "utf8");
  assert.match(menuParts, /--toast-bottom/, "OrderBar must set --toast-bottom so toasts never cover View order on phones");
  const menuCss = readFileSync("apps/customer/app/menu.module.css", "utf8");
  assert.match(menuCss, /\.chipRow \{[^}]*flex: none;[^}]*padding-bottom: 12px;/, "ChipRow must not flex-grow vertically in .body and must leave breathing room above the first menu section");
  assert.match(menuCss, /@media \(max-height: 640px\) \{[^}]*\.card \{ flex: 1 0 auto; overflow: visible; \}/, "OrderCard must delegate short-viewport scroll to its outer container without nested clipping");
});
