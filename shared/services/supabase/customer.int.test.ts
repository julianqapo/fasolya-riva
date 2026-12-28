// shared/services/supabase/customer.int.test.ts — the customer app's services on real rows (NO DUMMY DATA RULE): on the
// development copy of the cloud database two customers sign up with an email code, find Riva, sit at her tables by their QR
// codes, chat, leave, and Riva's owner asks one of them to confirm a debt, which she denies, then confirms with her phone in the app, as a
// real evening goes. Every customer a run makes deletes their account at the end, as a customer would. Skipped without the
// development cloud database. Not covered here: the own photo (file storage) and live updates (Realtime), which the
// development copy does not answer.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { startDevCloud, cloudSkip as skip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseCustomerServices } from "./customer.ts";
import { supabaseBills } from "./bills.ts";
import { supabaseCustomers } from "./customers.ts";
import { supabaseOnlineOrders } from "./online-orders.ts";
import { nextStep, type OnlineOrdersDb } from "../online-orders.ts";
import { newRequestKey } from "../request-key.ts";
import { DbError, errorCode } from "../errors.ts";
import type { BillsDb } from "../bills.ts";
import { CHAT_PAGE, joinChatPage, type CustomerServices } from "../customer.ts";
import type { SupabaseClient } from "@supabase/supabase-js";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const RIVA = 1, BURGER = 1001, TABLE_FIVE = 1000;   // sql_test/01_two_businesses.sql
let cloud: DevCloud, owner: SupabaseClient, bills: BillsDb, staff: OnlineOrdersDb, sara: CustomerServices, lana: CustomerServices;
const opened: number[] = [], people: CustomerServices[] = [];
const stamp = Date.now();

/** A customer signs up in the customer app: their email, the code from their mailbox, their name and nickname. */
async function signUp(name: string, nickname: string) {
  const c = supabaseCustomerServices(cloud.url, cloud.publishableKey);
  const email = `${nickname.toLowerCase()}.${stamp}@test.io`;
  await c.auth.sendCode(email, "ar");
  await c.auth.verifyCode(email, cloud.codeFor(email)!);
  await c.auth.register(name, nickname);
  people.push(c);
  return c;
}
/** A table bill at Riva and its QR code, opened by the owner. */
async function seat(number: number) {
  const place = (await bills.floor()).places.find((p) => p.number === number)?.id ?? await bills.addPlace(newRequestKey(), number, null);
  const id = await bills.openBill(newRequestKey(), place, "on_site");
  opened.push(id);
  return { id, token: (await bills.bill(id)).joinToken };
}
async function closeAll() {
  for (const id of opened) {
    const b = await bills.bill(id);
    if (!b.isClosed) await bills.close(newRequestKey(), id, b.lines.length ? { way: "write_off", note: "test evening ends" } : { way: "none", refundIdCurrency: (await bills.floor()).base.id });
  }
}

before(async () => {
  if (skip) return;
  cloud = await startDevCloud();
  owner = await cloud.owner(RIVA);
  bills = supabaseBills(owner, () => {});
  staff = supabaseOnlineOrders(owner, () => {});
  sara = await signUp("Sara Ali", "Sara");
  lana = await signUp("Lana Aziz", "Lana");
});
after(async () => {
  if (skip) return;
  try {
    await closeAll();
    for (const p of people) if ((await p.auth.current())?.profile) await p.account.deleteAccount();
  } finally { await cloud.close(); }
});

test("sign-up: a wrong code is refused; the right one signs in without an account; the name step makes it", { skip }, async () => {
  const c = supabaseCustomerServices(cloud.url, cloud.publishableKey);
  const email = `Mona.${stamp}@Test.io`;
  await c.auth.sendCode(email, "ar");
  const right = cloud.codeFor(email.toLowerCase())!;
  assert.ok(right, "the code is sent to the email written in small letters");
  assert.equal(await code(c.auth.verifyCode(email, right === "000000" ? "111111" : "000000")), "WRONG_CODE");
  const s = await c.auth.verifyCode(email, right);
  assert.deepEqual([s.email, s.profile], [email.toLowerCase(), null]);
  assert.equal(await code(c.auth.register("Mona", "x".repeat(31))), "INVALID_VALUE", "a nickname is at most 30 characters");
  assert.equal(await code(c.auth.register("Mona Karim", "")), "NICKNAME_REQUIRED", "a nickname is required (0291)");
  assert.equal(await code(c.auth.register("  ", "Mona")), "NAME_REQUIRED", "a name is required");
  assert.equal((await c.auth.current())?.profile ?? null, null, "neither refusal made an account");
  const p = await c.auth.register(" Mona Karim ", " Mona ");
  people.push(c);
  assert.deepEqual([p.name, p.nickname, p.colorMode, p.language, p.photoChoice, p.enableChat], ["Mona Karim", "Mona", "system", null, "default", true]);
  assert.equal((await c.auth.current())?.profile?.name, "Mona Karim");
});

test("the right code, then no answer: the same code again logs in; any other code, and the used one after Log out, is refused", { skip }, async () => {
  const phone = supabaseCustomerServices(cloud.url, cloud.publishableKey), email = `sara.${stamp}@test.io`;
  const realFetch = globalThis.fetch;
  try {
    await phone.auth.sendCode(email, "ar");
    const right = cloud.codeFor(email)!;
    globalThis.fetch = (u, o) => (String(u).includes("get_my_profile") ? Promise.reject(new TypeError("fetch failed")) : realFetch(u, o));
    assert.equal(await code(phone.auth.verifyCode(email, right)), "OFFLINE", "the code was accepted, her account could not be read");
    globalThis.fetch = realFetch;
    assert.equal(await code(phone.auth.verifyCode(email, right === "000000" ? "111111" : "000000")), "WRONG_CODE", "another code is checked as always");
    assert.equal((await phone.auth.verifyCode(` ${email.toUpperCase()} `, right)).profile?.name, "Sara Ali", "Log in again, the same code: she is in");
    await phone.auth.signOut();
    assert.equal(await code(phone.auth.verifyCode(email, right)), "WRONG_CODE", "logged out: a used code opens nothing");
  } finally { globalThis.fetch = realFetch; }
});

test("no internet: a kept login is \"not known\", never \"signed out\"; logging out still leaves this phone, and only this phone", { skip }, async () => {
  const phone = supabaseCustomerServices(cloud.url, cloud.publishableKey), email = `sara.${stamp}@test.io`;
  await phone.auth.sendCode(email, "ar");
  await phone.auth.verifyCode(email, cloud.codeFor(email)!);
  const realFetch = globalThis.fetch, now = Date.now, asked: string[] = [];
  const offline = () => { globalThis.fetch = () => Promise.reject(new TypeError("fetch failed")); };
  const online = () => { globalThis.fetch = (u, o) => { asked.push(String(u)); return realFetch(u, o); }; };
  try {
    offline();
    assert.equal(await code(phone.auth.current()), "OFFLINE", "the profile could not be read");
    Date.now = () => now() + 2 * 3600_000;   // she opens it two hours later: the login must be renewed, and cannot be
    const [read, write] = await Promise.all([code(phone.auth.current()), code(phone.profile.setLanguage("ar"))]);
    assert.ok(["OFFLINE", "TIMEOUT"].includes(read), `not signed out: not known (${read})`);
    assert.ok(["OFFLINE", "TIMEOUT"].includes(write), `a write says the same, never "log in again" (${write})`);
    online();
    assert.equal((await phone.auth.current())?.profile?.name, "Sara Ali", "the internet is back: she never logged in again");
    Date.now = now;
    offline();
    await phone.auth.signOut();
    online();
    assert.equal(await phone.auth.current(), null, "logged out with no internet, and it stays so when it is back");
    await phone.auth.sendCode(email, "ar");
    await phone.auth.verifyCode(email, cloud.codeFor(email)!);
    await phone.auth.signOut();
    assert.ok(asked.some((u) => u.includes("/logout?scope=local")), "the cloud is told to end this device's login");
    assert.equal(asked.some((u) => u.includes("/logout?scope=global")), false, "and never the login on her other devices");
    assert.equal((await sara.auth.current())?.profile?.name, "Sara Ali");
  } finally { globalThis.fetch = realFetch; Date.now = now; }
});

test("profile: name, nickname, theme and light or dark are saved; a nickname too long is refused and nothing changes", { skip }, async () => {
  await lana.profile.update({ name: "Lana A.", nickname: "Lana", colorMode: "dark" });
  const p = (await lana.auth.current())!.profile!;
  assert.deepEqual([p.name, p.nickname, p.colorMode], ["Lana A.", "Lana", "dark"]);
  assert.equal(await code(lana.profile.update({ name: "Lana", nickname: "x".repeat(31), colorMode: "light" })), "INVALID_VALUE");
  assert.equal((await lana.auth.current())!.profile!.colorMode, "dark");
  // her language (customer.language, 0199): none chosen at first, then saved and back with her account
  await lana.profile.setLanguage("ku");
  assert.equal((await lana.auth.current())!.profile!.language, "ku");
  assert.equal(await code(lana.profile.setLanguage("fr" as "ku")), "INVALID_VALUE");
  const none = await lana.account.setPhoto("none");
  assert.deepEqual([none.photoChoice, (await lana.auth.current())!.profile!.photoChoice], ["none", "none"], "initials instead of a picture");
  assert.equal(await code(lana.account.setPhoto("own")), "INVALID_VALUE", "their own photo needs the file");
});

test("places: Riva is found by name and opens by her link; a pinned place comes first; a link nobody has is null", { skip }, async () => {
  const found = (await sara.places.search({ text: "Riva", type: "", near: null, offset: 0 })).results;
  const riva = found.find((p) => p.id === RIVA)!;
  assert.deepEqual([riva.slug, riva.type, riva.pinned], ["riva", "restaurant", false]);
  await sara.places.pin(RIVA, true);
  const all = (await sara.places.search({ text: "", type: "", near: null, offset: 0 })).results;
  assert.deepEqual([all[0].id, all[0].pinned], [RIVA, true]);
  assert.equal((await lana.places.search({ text: "", type: "", near: null, offset: 0 })).results.find((p) => p.id === RIVA)?.pinned, false,
    "a pin is only her own");
  await sara.places.pin(RIVA, false);
  const info = (await sara.place.get("riva"))!;
  assert.deepEqual([info.id, info.isClosed, info.currency.code], [RIVA, false, "IQD"]);
  assert.equal(await sara.place.get(`nobody-${stamp}`), null);
  assert.ok((await sara.place.menu(RIVA)).some((d) => d.id === BURGER));
});

test("account: a phone and a delivery address from the city list are saved and removed; only her own", { skip }, async () => {
  await sara.account.addContact(" 07701234567 ");
  const [phone] = await sara.account.contacts();
  assert.equal(phone.phone, "07701234567");
  assert.deepEqual(await lana.account.contacts(), [], "Lana never sees Sara's phone");
  assert.equal(await code(lana.account.removeContact(phone.id)), "NOT_FOUND");
  const city = (await sara.account.cities("Baghdad"))[0];
  assert.equal(city.name.en, "Baghdad");
  await sara.account.addAddress(city.id, "Street 14", "");
  const [home] = await sara.account.addresses();
  assert.deepEqual([home.idCity, home.street, home.unit, home.city?.en], [city.id, "Street 14", null, "Baghdad"]);
  await sara.account.removeAddress(home.id);
  await sara.account.removeContact(phone.id);
  assert.deepEqual([await sara.account.contacts(), await sara.account.addresses()], [[], []]);
});

test("at the table: each joins her bill by its QR code; a wrong code is refused; she sees her seat and her bill and asks for it", { skip }, async () => {
  const five = await seat(5), seven = await seat(77);
  assert.equal(await code(sara.table.join(RIVA, five.id, "00000000-0000-4000-8000-000000000000")), "NOT_FOUND", "another bill's code");
  await sara.table.join(RIVA, five.id, five.token);
  await lana.table.join(RIVA, seven.id, seven.token);
  const s = (await sara.place.seat())!;
  assert.deepEqual([s.idBusiness, s.slug, s.place], [RIVA, "riva", "5"]);
  await bills.send(newRequestKey(), five.id, [{ idProduct: BURGER, quantity: 1 }]);
  const b = (await sara.table.bill(RIVA))!;
  assert.deepEqual([b.idReservation, b.table, b.askedAt], [five.id, "5", null]);
  await sara.table.askForBill(RIVA);
  assert.ok((await sara.table.bill(RIVA))!.askedAt);
  assert.equal(await lana.table.bill(1 + RIVA), null, "nothing at a place she is not at");
});

test("chat: Lana asks Sara, Sara accepts, they write; a block ends it and Lana can no longer ask; unblocked she can", { skip }, async () => {
  const saraHere = (await lana.table.people(RIVA)).find((p) => p.nickname === "Sara")!;
  assert.equal(saraHere.table, "5");
  await lana.table.askToChat(RIVA, saraHere.idJoin);
  assert.equal(await code(lana.table.askToChat(RIVA, saraHere.idJoin)), "CHAT_EXISTS", "a second tap");
  const asked = (await sara.table.chats(RIVA)).find((c) => c.nickname === "Lana")!;
  assert.deepEqual([asked.status, asked.askedByMe, asked.table], ["requested", false, "77"]);
  await sara.table.answerChat(RIVA, asked.id, true);
  await lana.table.send(RIVA, asked.id, "Hi from table 77");
  await sara.table.send(RIVA, asked.id, "Hi!");
  const lanaView = await lana.table.messages(RIVA, asked.id), saraView = await sara.table.messages(RIVA, asked.id);
  assert.deepEqual(lanaView.messages.map((m) => [m.mine, m.body]), [[true, "Hi from table 77"], [false, "Hi!"]]);
  assert.deepEqual(saraView.messages.map((m) => [m.mine, m.body]), [[false, "Hi from table 77"], [true, "Hi!"]]);
  assert.deepEqual([lanaView.more, saraView.more], [false, false], "two messages: nothing waits before them");
  assert.equal(lanaView.code?.length, 6, "six pictures");
  assert.deepEqual(lanaView.code, saraView.code, "both phones show the same pictures (CHAT ENCRYPTION RULE)");
  await sara.table.block(RIVA, null, asked.id);
  assert.deepEqual((await sara.account.blocks()).map((b) => b.nickname), ["Lana"]);
  assert.equal((await lana.table.people(RIVA)).some((p) => p.nickname === "Sara"), false, "Sara is gone from Lana's list");
  await sara.account.unblock((await sara.account.blocks())[0].id);
  assert.deepEqual(await sara.account.blocks(), []);
  await sara.account.setChat(false);
  assert.equal((await lana.table.people(RIVA)).some((p) => p.nickname === "Sara"), false, "chat off: in nobody's list");
  assert.equal(await code(sara.table.askToChat(RIVA, (await sara.table.people(RIVA)).find((p) => p.nickname === "Lana")?.idJoin ?? 0)),
    "CHAT_OFF");
  await sara.account.setChat(true);
});

test("a long chat: 50 at a time, newest first; scrolling up reads the 50 before; what comes later joins at the end", { skip }, async () => {
  // Lana asks Sara again (unblocked above) and writes 52 messages, one after another, as a long evening goes
  const saraHere = (await lana.table.people(RIVA)).find((p) => p.nickname === "Sara")!;
  await lana.table.askToChat(RIVA, saraHere.idJoin);
  const chat = (await sara.table.chats(RIVA)).find((c) => c.nickname === "Lana" && c.status === "requested")!;
  await sara.table.answerChat(RIVA, chat.id, true);
  for (let i = 1; i <= CHAT_PAGE + 2; i++) await lana.table.send(RIVA, chat.id, `m${i}`);
  const saved = async () => (await cloud.admin.query("SELECT id FROM public.customer_chat_message WHERE id_business = $1 AND id_customer_chat = $2 ORDER BY id",
    [RIVA, chat.id])).rows.map((r) => Number(r.id));
  const all = await saved();
  assert.equal(all.length, 52, "every message is saved");
  const ids = (v: { messages: { id: number }[] }) => v.messages.map((m) => m.id);
  const bodies = (v: { messages: { body: string | null }[] }) => v.messages.map((m) => m.body);
  // opened: the newest 50, oldest to newest, and older ones wait
  const newest = await sara.table.messages(RIVA, chat.id);
  assert.deepEqual(bodies(newest), Array.from({ length: CHAT_PAGE }, (_, i) => `m${i + 3}`));
  assert.equal(newest.more, true);
  assert.ok(newest.messages.every((m) => !m.mine), "Lana's, opened on Sara's phone");
  // scrolled to the top: the 2 before, and nothing before them
  let held = joinChatPage(undefined, newest, "newest");
  const older = await sara.table.messages(RIVA, chat.id, { before: held.messages[0].id });
  assert.deepEqual([bodies(older), older.more], [["m1", "m2"], false]);
  held = joinChatPage(held, older, "older");
  assert.deepEqual([ids(held), held.older], [all, false], "every message once, in order");
  // Lana writes while Sara reads further up: only the new one is read, and it joins at the end
  await lana.table.send(RIVA, chat.id, "I'm outside");
  const newer = await sara.table.messages(RIVA, chat.id, { after: held.messages.at(-1)!.id });
  assert.deepEqual([bodies(newer), newer.more], [["I'm outside"], false]);
  held = joinChatPage(held, newer, "newer");
  assert.deepEqual([ids(held), held.older], [await saved(), false], "her 52 stay, the new one at the end, none twice");
  // a phone away while more than 50 came holds only m1: it starts again from the newest 50, and scrolling up fills the rest
  let away = joinChatPage(undefined, await sara.table.messages(RIVA, chat.id, { before: all[1] }), "newest");
  assert.deepEqual([bodies(away), away.older], [["m1"], false]);
  const back = await sara.table.messages(RIVA, chat.id, { after: all[0] });
  assert.equal(back.more, true, "52 came after m1: more than a page");
  away = joinChatPage(away, back, "newer");
  assert.deepEqual([away.messages[0].body, away.messages.length, away.older], ["m4", CHAT_PAGE, true], "no gap is kept inside");
  away = joinChatPage(away, await sara.table.messages(RIVA, chat.id, { before: away.messages[0].id }), "older");
  assert.deepEqual([ids(away), away.older], [ids(held), false]);
  // a chat that is not hers is never read
  assert.equal(await code(sara.table.messages(RIVA, chat.id + 1_000_000)), "NOT_FOUND");
});

test("a debt: staff ask Sara at table 5 by her nickname; she denies, is asked again and confirms with her phone; only then the bill closes on her", { skip }, async () => {
  const five = opened[0];
  const split = (debtRequest: number) => ({ way: "split" as const, debts: [{ debtRequest, amount: 15000, name: `Sara Ali ${stamp}` }], writeOff: 0, note: "" });
  const seat = (await bills.debts(five)).people.find((p) => p.nickname === "Sara")!;
  assert.deepEqual(Object.keys(seat).sort(), ["idJoin", "nickname"], "staff see who sits there, never a phone or an email");
  const first = await bills.askDebt(seat.idJoin, 15000);
  assert.equal(await code(bills.askDebt(seat.idJoin, 15000)), "DEBT_ALREADY_ASKED", "a second tap");
  assert.deepEqual(await lana.account.debtRequests(), [], "only the one asked sees it");
  const ask = (await sara.account.debtRequests()).find((d) => d.id === first)!;
  assert.deepEqual([ask.placeName, ask.amount, ask.currency.code], [(await sara.place.get("riva"))!.name, 15000, "IQD"]);
  assert.equal(await code(bills.close(newRequestKey(), five, split(first))), "DEBT_NOT_CONFIRMED");
  await sara.account.answerDebtRequest(ask, false, null);
  assert.equal(await code(bills.close(newRequestKey(), five, split(first))), "DEBT_DENIED");
  assert.deepEqual((await bills.debts(five)).requests.filter((r) => r.id === first).map((r) => [r.status, r.name, r.phone]),
    [["denied", null, null]], "a denial shares nothing");
  await bills.removeDebt(first);
  const second = await bills.askDebt(seat.idJoin, 15000);
  const again = (await sara.account.debtRequests()).find((d) => d.id === second)!;
  assert.equal(await code(sara.account.answerDebtRequest(again, true, null)), "PHONE_REQUIRED", "a phone the place may call");
  await sara.account.addContact("07709876543");
  const [phone] = await sara.account.contacts();
  await sara.account.answerDebtRequest(again, true, phone.id);
  await sara.account.answerDebtRequest(again, true, phone.id);   // a retry answers the same
  assert.deepEqual((await bills.debts(five)).requests.filter((r) => r.id === second).map((r) => [r.status, r.name, r.phone]),
    [["confirmed", "Sara Ali", "07709876543"]], "her name and phone only now");
  // a name already taken by another business_customer refuses with CUSTOMER_NAME_TAKEN and names this exact debt_request
  const takenName = `Taken ${stamp}`;
  await supabaseCustomers(owner, () => {}).findOrAdd(takenName, null);
  await assert.rejects(
    bills.close(newRequestKey(), five, { way: "split", debts: [{ debtRequest: second, amount: 15000, name: takenName }], writeOff: 0, note: "" }),
    (e: unknown) => e instanceof DbError && e.code === "CUSTOMER_NAME_TAKEN" && e.table === "debt_request" && e.recordId === second,
    "refusal carries the clashing debt_request id so the Bill screen focuses that guest",
  );
  await bills.close(newRequestKey(), five, split(second));
  // once linked to the business, picking her app-customer row by hand on another bill is still refused without a fresh confirmation
  const saraId = (await sara.auth.current())!.profile!.id;
  const saraRow = (await owner.from("business_customer").select("id").eq("id_business", RIVA).eq("id_customer", saraId).eq("is_deleted", false).single()).data!;
  const extraBill = await bills.openBill(newRequestKey(), null, "takeaway");
  opened.push(extraBill);
  await bills.send(newRequestKey(), extraBill, [{ idProduct: BURGER, quantity: 1 }]);
  assert.equal(await code(bills.close(newRequestKey(), extraBill, { way: "debt", idCustomer: Number(saraRow.id) })),
    "DEBT_NEEDS_CONFIRMATION");
  const [debt] = (await sara.account.debts()).filter((d) => d.idBusiness === RIVA);
  assert.deepEqual([debt.amount, debt.stillOwed, debt.status], [15000, 15000, "confirmed"], "she said yes already: not asked twice");
  assert.deepEqual(await lana.account.debts(), [], "only her own");
  assert.equal(await code(sara.account.answerDebt(debt, false)), "DEBT_ALREADY_ANSWERED");
  await sara.account.removeContact(phone.id);
  const v = (await sara.orders.visits(0)).visits.find((x) => x.idReservation === five)!;
  assert.deepEqual([v.place.slug, v.table, v.type], ["riva", "5", "on_site"]);
  assert.deepEqual([v.myDebt, v.myOwed], [15000, 15000], "History shows her own debt on it (0312)");
  const has = (r: { visits: { idReservation: number; place: { slug: string } }[] }) => r.visits.some((x) => x.idReservation === five && x.place.slug === "riva");
  assert.ok(has(await sara.orders.visits(0, { status: "unpaid", from: null, to: null })), "unpaid: she still owes on it");
  assert.ok(!has(await sara.orders.visits(0, { status: "paid", from: null, to: null })));
  assert.ok(!has(await lana.orders.visits(0, { status: "unpaid", from: null, to: null })), "never unpaid for Lana: the debt is Sara's");
  assert.equal(await sara.place.seat(), null, "a closed bill ends her seat");
});

test("leaving the table ends the chat for both; a takeaway on its way stops her from deleting her account; a waiting one is cancelled by it", { skip }, async () => {
  await lana.table.leave(RIVA);
  assert.equal(await lana.place.seat(), null);
  assert.equal(await code(lana.table.chats(RIVA)), "NOT_SEATED");
  const ids = [(await sara.auth.current())!.profile!.id, (await lana.auth.current())!.profile!.id];
  assert.equal((await cloud.admin.query(`SELECT count(*)::int AS n FROM public.customer_chat WHERE id_business = $1
    AND id_customer_requester = ANY($2::uuid[]) AND id_customer_receiver = ANY($2::uuid[])`, [RIVA, ids])).rows[0].n, 0, "the chat is deleted for both");
  // Riva approves a takeaway: while it is on its way her account stays
  const group = await lana.place.checkout(newRequestKey(), RIVA, [{ idProduct: BURGER, quantity: 1 }], "takeaway");
  const { idReservation } = await staff.approve(group, []);
  opened.push(idReservation!);
  assert.equal((await lana.orders.mine()).tracking.find((x) => x.idReservation === idReservation)?.group, group,
    "approved, it is still the order she placed, so the page she has open stays on it");
  assert.equal(await code(lana.account.deleteAccount()), "ORDER_ACTIVE");
  const o = (await staff.approved({ sort: "bill", descending: true, offset: 0 })).rows.find((r) => r.idBill === idReservation)!;
  await staff.setStep(o.id, nextStep(o));
  await bills.close(newRequestKey(), idReservation!, { way: "write_off", note: "test evening ends" });   // ready and closed: picked up
  // a second one still waiting for Riva is cancelled by the deletion, so staff never approve an order nobody will take
  const waiting = await lana.place.checkout(newRequestKey(), RIVA, [{ idProduct: BURGER, quantity: 1 }], "takeaway");
  await lana.account.deleteAccount();
  assert.equal((await lana.auth.current())?.profile ?? null, null);
  assert.equal((await staff.listWaiting()).orders.some((w) => w.orderGroup === waiting), false);
});

test("a garbled QR code is refused as not found, never as \"something went wrong\"", { skip }, async () => {
  const t = await seat(78);
  for (const garbled of ["wrong", t.token.slice(0, 13), `${t.token}x`]) {
    assert.equal(await code(sara.table.join(RIVA, t.id, garbled)), "NOT_FOUND", garbled);
  }
  assert.equal(await code(sara.table.join(RIVA, Number.NaN, t.token)), "NOT_FOUND", "a bill number that is not a number");
});

test("a debt shows in the currency of the place that gave it", { skip }, async () => {
  const [debt] = await sara.account.debts();
  assert.equal(debt.currency.code, "IQD");
});
