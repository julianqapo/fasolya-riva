// shared/services/supabase/push.int.test.ts — push notifications on real rows (NO DUMMY DATA RULE, CLAUDE.md section 8): on
// the development copy of the cloud database Riva's owner and a customer turn notifications on (save_push_subscription,
// the call supabase/push.ts makes once the browser said yes), the customer orders a takeaway, and the kitchen marks it
// ready; each change in the database queues its notification, and the push sender's own steps (push_batch, the words of
// message.ts, push_done) find the right devices in the right language. The one stand-in is the phone's push service
// itself: the device addresses are made up and nothing is sent. Skipped without the development cloud database.
import { test, before, after } from "node:test";
import assert from "node:assert/strict";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { startDevCloud, cloudSkip as skip, type DevCloud } from "./dev-cloud.int.ts";
import { supabaseCustomerServices } from "./customer.ts";
import { supabaseOnlineOrders } from "./online-orders.ts";
import { supabaseBills } from "./bills.ts";
import { supabasePush } from "./push.ts";
import { newRequestKey } from "../request-key.ts";
import { errorCode } from "../errors.ts";
import { toDbError } from "./errors.ts";
import { nextStep, type OnlineOrdersDb } from "../online-orders.ts";
import type { BillsDb } from "../bills.ts";
import type { CustomerServices } from "../customer.ts";
import { messageFor, type Audience, type Data, type Event, type Language } from "../../../cloud/functions/push-sender/message.ts";

const code = (p: Promise<unknown>) => p.then(() => "OK", errorCode);
const RIVA = 1, BURGER = 1001;
const stamp = Date.now();
type Device = { endpoint: string; language: Language };
type Row = { id_business: number; id: number; event: Event; audience: Audience; data: Data; devices: Device[] };
let cloud: DevCloud, owner: SupabaseClient, staff: OnlineOrdersDb, bills: BillsDb, lana: CustomerServices, lanaPhone: SupabaseClient;
const opened: number[] = [];
const device = (who: string) => `https://fcm.googleapis.com/fcm/send/${who}-${stamp}`;

/** What supabase/push.ts saves once the browser said yes: this device's address and keys, the language, the app. */
const save = async (c: SupabaseClient, endpoint: string, language: Language, app: "staff" | "customer") =>
  await c.rpc("save_push_subscription", { p_endpoint: endpoint, p_p256dh: "BNc1", p_auth_secret: "k2", p_language: language, p_app: app })
    .then(({ error }) => { if (error) throw toDbError(error); });
/** The push sender's run: it takes every waiting notification and marks each one sent, telling which devices are gone. */
async function senderRun(gone: string[] = []): Promise<Row[]> {
  const taken: Row[] = [];
  for (;;) {
    const b = (await cloud.admin.query("SELECT public.push_batch(100) AS b")).rows[0].b as Row[];
    if (!b.length) return taken;
    for (const r of b) {
      await cloud.admin.query("SELECT public.push_done($1, $2, $3)", [r.id_business, r.id, gone.filter((g) => r.devices.some((d) => d.endpoint === g))]);
      taken.push(r);
    }
  }
}
const mine = (rows: Row[]) => rows.map((r) => ({ ...r, devices: r.devices.filter((d) => d.endpoint.endsWith(`-${stamp}`)) }))
  .filter((r) => r.devices.length);

before(async () => {
  if (skip) return;
  cloud = await startDevCloud();
  owner = await cloud.owner(RIVA);
  staff = supabaseOnlineOrders(owner, () => {});
  bills = supabaseBills(owner, () => {});
  lana = supabaseCustomerServices(cloud.url, cloud.publishableKey);
  const email = `lana.push.${stamp}@test.io`;
  await lana.auth.sendCode(email, "ar");
  await lana.auth.verifyCode(email, cloud.codeFor(email)!);
  await lana.auth.register("Lana Aziz", "Lana");
  // the same customer on her phone's browser, where the notifications switch is
  lanaPhone = createClient(cloud.url, cloud.publishableKey, { auth: { persistSession: false } });
  await lanaPhone.auth.signInWithOtp({ email });
  await lanaPhone.auth.verifyOtp({ email, token: cloud.codeFor(email)!, type: "email" });
  await senderRun();   // what earlier runs left waiting is sent first
});
after(async () => {
  if (skip) return;
  try {
    for (const id of opened) {
      const b = await bills.bill(id);
      if (!b.isClosed) await bills.close(newRequestKey(), id, { way: "write_off", note: "test evening ends" });
    }
    await save(owner, device("owner"), "ku", "staff").then(() => owner.rpc("remove_push_subscription", { p_endpoint: device("owner"), p_app: "staff" }));
    if ((await lana.auth.current())?.profile) await lana.account.deleteAccount();
    await senderRun();
  } finally { await cloud.close(); }
});

test("outside a browser there is no push: the switch says so and turning it on is refused with its reason", { skip }, async () => {
  const p = supabasePush(owner, "staff", "BKey");
  assert.equal(await p.state(), "unsupported");
  assert.equal(await code(p.turnOn("en")), "PUSH_UNSUPPORTED");
});

test("a browser whose push service the cloud does not take: refused with its reason, and the switch reads off", { skip }, async () => {
  // the one stand-in is the browser's own push (a device a test cannot reach): it said yes and holds a subscription at an
  // address that is no push service's; the cloud's refusal is the database's own (fn_push_address_ok, 0394)
  const g = globalThis as Record<string, unknown>, was = { window: g.window, navigator: Object.getOwnPropertyDescriptor(globalThis, "navigator") };
  let held: { endpoint: string; toJSON(): object; unsubscribe(): Promise<boolean> } | null = {
    endpoint: `https://push.example.test/other-${stamp}`, toJSON: () => ({ keys: { p256dh: "BNc1", auth: "k2" } }),
    unsubscribe: async () => { held = null; return true; } };
  const notification = Object.assign(class {}, { permission: "granted", requestPermission: async () => "granted" });
  g.window = { PushManager: class {}, Notification: notification, matchMedia: () => ({ matches: false }) };
  g.Notification = notification;
  Object.defineProperty(globalThis, "navigator", { configurable: true, value: { userAgent: "Mozilla/5.0 (X11; Linux x86_64)", maxTouchPoints: 0,
    serviceWorker: { ready: Promise.resolve({ pushManager: { getSubscription: async () => held, subscribe: async () => held } }) } } });
  try {
    const sub = held!;
    for (const turn of ["turnOn", "refresh"] as const) {   // the switch, and the save at every later opening of the app
      held = sub;
      const p = supabasePush(lanaPhone, "customer", "BKey");
      assert.equal(await p.state(), "on", "the browser alone says on");
      assert.equal(await code(p[turn]("ar")), "PUSH_UNSUPPORTED");
      assert.equal(await p.state(), "off", `${turn}: the browser gave its subscription up`);
    }
    assert.equal(Number((await cloud.admin.query("SELECT count(*) AS n FROM public.customer_push_subscription WHERE endpoint = $1", [sub.endpoint])).rows[0].n), 0);
  } finally {
    g.window = was.window; delete g.Notification;
    if (was.navigator) Object.defineProperty(globalThis, "navigator", was.navigator);
  }
});

test("an app order reaches the owner's device in their language; ready, it reaches the customer's in hers", { skip }, async () => {
  await save(owner, device("owner"), "ku", "staff");
  await save(lanaPhone, device("lana"), "ar", "customer");
  const group = await lana.place.checkout(newRequestKey(), RIVA, [{ idProduct: BURGER, quantity: 2 }], "takeaway");
  const [arrived] = mine(await senderRun());
  assert.deepEqual([arrived.event, arrived.audience, arrived.devices], ["online_order", "staff", [{ ...arrived.devices[0], endpoint: device("owner"), language: "ku" }]]);
  const m = messageFor(arrived.event, arrived.audience, arrived.data, "ku");
  assert.ok(m.title && m.body && m.url.startsWith("/"), "the owner's notification has its Kurdish words and opens a page");

  const { idReservation } = await staff.approve(group, []);
  opened.push(idReservation!);
  const o = (await staff.approved({ sort: "bill", descending: true, offset: 0 })).rows.find((r) => r.idBill === idReservation)!;
  await staff.setStep(o.id, nextStep(o));   // the kitchen marks it ready
  const ready = mine(await senderRun());
  const toLana = ready.find((r) => r.audience === "customer")!;
  assert.deepEqual([toLana.event, toLana.devices.map((d) => [d.endpoint, d.language])], ["order_done", [[device("lana"), "ar"]]]);
  assert.ok(messageFor("order_done", "customer", toLana.data, "ar").title, "her notification is in Arabic");
  assert.equal(await senderRun().then((r) => mine(r).length), 0, "each notification is sent once");
});

test("a device the push service calls gone is forgotten; a switched-off one gets nothing; a waiter cannot save a customer's", { skip }, async () => {
  await save(owner, device("owner"), "ku", "staff");
  const one = await lana.place.checkout(newRequestKey(), RIVA, [{ idProduct: BURGER, quantity: 1 }], "takeaway");
  assert.equal(mine(await senderRun([device("owner")])).length, 1, "sent once, and the push service said the phone is gone");
  await lana.orders.cancel(RIVA, one);
  const two = await lana.place.checkout(newRequestKey(), RIVA, [{ idProduct: BURGER, quantity: 1 }], "takeaway");
  assert.deepEqual(mine(await senderRun()), [], "the gone device is no longer asked");
  await lana.orders.cancel(RIVA, two);

  const { error } = await lanaPhone.rpc("remove_push_subscription", { p_endpoint: device("lana"), p_app: "customer" });
  assert.equal(error, null);
  assert.equal((await cloud.admin.query("SELECT count(*)::int AS n FROM public.customer_push_subscription WHERE endpoint = $1", [device("lana")])).rows[0].n, 0);
  assert.equal(await code(save(await cloud.waiter(), device("waiter"), "en", "customer")), "NO_PERMISSION");
  assert.equal(await code(save(lanaPhone, device("lana"), "fr" as Language, "customer")), "INVALID_VALUE");
});
