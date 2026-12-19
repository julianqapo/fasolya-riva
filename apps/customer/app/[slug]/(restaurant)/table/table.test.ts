// apps/customer/app/[slug]/(restaurant)/table/table.test.ts — the table page says only what it knows: its open tab and chat follow its
// address, a place or bill that could not be read is never shown as "not at a table" or a bill of 0, and each chat keeps its
// own messages and half-written text. What the hooks do with it is checked in the browser (docs/shared/ui/test-checklist.md).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { addressOf, putBack, readAddress } from "./table.address.ts";
import { billShown } from "./table.bill.ts";

const at = (q: string) => readAddress(new URLSearchParams(q));
const read = (f: string) => readFileSync(new URL(f, import.meta.url), "utf8");

test("the address says the tab and the chat, and nothing strange in it opens anything", () => {
  assert.deepEqual(at(""), { tab: "menu", chat: null });
  assert.deepEqual(at("tab=chat&chat=5"), { tab: "chat", chat: 5 });
  assert.deepEqual(at("tab=gifts&chat=5"), { tab: "gifts", chat: null }, "a chat is open only on its own tab");
  for (const bad of ["tab=kitchen", "tab=", "tab=toString"]) assert.deepEqual(at(bad), { tab: "menu", chat: null }, bad);
  for (const bad of ["abc", "0", "-3", "1.5", "1e99", ""]) assert.equal(at(`tab=chat&chat=${bad}`).chat, null, bad);
  for (const [tab, chat] of [["menu", null], ["bill", null], ["gifts", null], ["chat", null], ["chat", 5]] as const)
    assert.deepEqual(at(addressOf(tab, chat)), { tab, chat }, "what the page writes is what it reads");
});

test("a message that did not go out comes back, before what was typed since", () => {
  assert.equal(putBack("Hi Lana", undefined), "Hi Lana");
  assert.equal(putBack("Hi Lana", "  "), "Hi Lana");
  assert.equal(putBack("Hi Lana", "are you there?"), "Hi Lana are you there?");
});

test("guard: the tab and the chat have no second copy that the bell's link would not change", () => {
  const logic = read("./table.logic.ts");
  assert.match(logic, /readAddress\(params\)/);
  assert.doesNotMatch(logic, /set(ChatId|TabValue)\(/);
  assert.match(logic, /useState<Record<number, ChatPages>>/, "messages are kept per chat");
  assert.match(logic, /useState<Record<number, string>>/, "and so is a half-written one");
  assert.match(logic, /if \(chatId && id !== null\) void table\.chats\(id\)/, "a chat accepted in the bell is read at once, not 20 seconds later");
});

test("guard: a chat is read 50 at a time, newest first, one read after another, and older ones keep the screen still", () => {
  const logic = read("./table.logic.ts"), parts = read("./table.sections.tsx"), css = read("./table.module.css");
  // each read starts where the one before it ended (joinChatPage): asked by message id, never by position, so a message that
  // arrives while Sara scrolls up is never shown twice
  assert.match(logic, /reads\.current\.get\(c\) \?\? Promise\.resolve\(\)\)\.then\(/, "a chat's reads wait for each other");
  assert.match(logic, /kind === "older" \? \{ before: first \} : kind === "newer" \? \{ after: last \} : \{\}/);
  assert.match(logic, /joinChatPage\(had, v, kind\)/);
  assert.match(logic, /await readPage\(chatId, "newer"\)/, "a live change reads only what came after the last message held");
  // scrolling up asks; the older ones put above move the box by as much as the old first message moved
  assert.match(parts, /onScroll=\{\(e\) => scrolled\(e\.currentTarget\)\}/);
  assert.match(parts, /if \(up && el\.scrollTop < 200\) s\.showOlder\(\)/);
  assert.match(parts, /el\.scrollTop \+= now - was\.at/);
  assert.match(parts, /data-message=\{m\.id\}/);
  assert.match(css, /\.msgs \{[^}]*overflow-anchor: none/, "the browser's anchoring would move it a second time");
  assert.match(parts, /s\.older \? <Loading t=\{t\} count=\{1\} \/> : <p className=\{`\$\{ui\.sub\} \$\{styles\.chatStart\}`\}>\{t\("chat_start"/);
});

test("guard: a place, a menu or a bill that could not be read is never shown as empty", () => {
  const parts = read("./table.sections.tsx"), order = read("../../../order.logic.ts"), menu = read("../../../menu-parts.tsx");
  assert.match(parts, /s\.o\.loadError && s\.o\.place === undefined\) return <PageFailure/);
  assert.match(parts, /if \(!b\) return/);
  assert.doesNotMatch(parts, /total \?\? 0/, "no bill of 0 while it is not known");
  assert.doesNotMatch(order, /setPlace\(null\)/, "null means nobody has this link, and only the cloud says that");
  assert.match(menu, /if \(!o\.menuRead\) return o\.loadError \? <PageFailure/, "no dishes yet is said only of a menu that was read");
});

test("guard: a place not taking orders says so wherever its menu shows", () => {
  for (const f of ["./table.view.phone.tsx", "./table.large.tsx", "../../[slug].view.phone.tsx", "../../../menu-parts.tsx"])
    assert.match(read(f), /<NotTaking t=\{t\} o=\{(s\.)?o\} \/>/, f);
});

test("Bill: the whole table merges the same dish again; Only mine shows the customer's own and their total (0292)", () => {
  const bill = { idReservation: 1, joinToken: "x", table: "4", since: "", askedAt: null, total: 48000, paid: 0, myTotal: 30000, payOnline: false, payMethods: [], online: [], payAmounts: null,
    lines: [{ idProduct: 5000, quantity: 2, price: 1500, mine: false }, { idProduct: 5001, quantity: 1, price: 15000, mine: false },
      { idProduct: 5001, quantity: 2, price: 15000, mine: true }] };
  assert.deepEqual(billShown(bill, false), { total: 48000, lines: [{ idProduct: 5000, quantity: 2, price: 1500 }, { idProduct: 5001, quantity: 3, price: 15000 }] });
  assert.deepEqual(billShown(bill, true), { total: 30000, lines: [{ idProduct: 5001, quantity: 2, price: 15000 }] });
  assert.deepEqual(billShown({ ...bill, myTotal: 0, lines: bill.lines.filter((l) => !l.mine) }, true), { total: 0, lines: [] }, "nothing ordered from this phone");
});
