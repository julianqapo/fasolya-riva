// apps/customer/app/chat-switch.test.ts — guard: "Open to chat" is one switch in two places, Account → Chats and the table
// page's Chat tab (owner, 2026-12-02), so a seated customer can go hidden without leaving the table. Both must call the
// same service (set_enable_chat), have their help, and say the same words in every language (STRICT SCREEN RULES 28: one
// look for one thing). Why: a copy that drifts would tell the customer two different things about the same switch.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const TABLE = "apps/customer/app/[slug]/(restaurant)/table";
const ACCOUNT = "apps/customer/app/account";
const read = (f: string) => readFileSync(f, "utf8");
const KEYS = ["chat_on", "chat_on.hint_on", "chat_on.hint_off", "chat_turned_on", "chat_turned_off",
  "help.chat-switch.summary", "help.chat-switch.step.1"];

test("the table's Chat tab and Account both draw the switch, with its help, through set_enable_chat", () => {
  for (const dir of [TABLE, ACCOUNT]) {
    const name = dir === TABLE ? "table" : "account";
    assert.match(read(`${dir}/${name}.sections.tsx`), /<Switch data-help="chat-switch"/, `${name} draws the switch`);
    assert.match(read(`${dir}/${name}.logic.ts`), /account\.setChat\(on\)/, `${name} calls set_enable_chat`);
    assert.match(read(`${dir}/${name}.help.ts`), /b\("chat-switch", "chat_on"\)/, `${name} explains the switch`);
  }
});

test("the switch says the same words on the table page and in Account, in every language", () => {
  for (const lang of ["en", "ar", "syr", "ku"]) {
    const table = JSON.parse(read(`${TABLE}/i18n/${lang}.json`)), account = JSON.parse(read(`${ACCOUNT}/i18n/${lang}.json`));
    for (const k of KEYS) {
      assert.ok(table[k], `${lang}: the table page has "${k}"`);
      assert.equal(table[k], account[k], `${lang}: "${k}" is the same as Account's`);
    }
  }
});

test("Your chat is off points to the switch on the same tab, not to Account", () => {
  const en = JSON.parse(read(`${TABLE}/i18n/en.json`));
  assert.doesNotMatch(en["error.CHAT_OFF"], /Account/);
  assert.match(en["error.CHAT_OFF"], /Open to chat/);
});
