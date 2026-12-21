// shared/services/supabase/passkey.int.test.ts — Face ID and fingerprint sign-in (PASSKEY SIGN-UP RULE) against the real
// development Supabase project: the customer-signup cloud function, Supabase's own passkey checks, the customer API and
// the database, as a customer goes through them. Sara makes her account with Face ID, with no email (her name and nickname
// are required at the name step: 0291), signs in
// again with her passkey, adds her second phone, removes it, and deletes her account; Omar closes Face ID, and his login is
// removed at once (owner, 2026-12-12: nothing kept without the finger). The phone's Face ID is the one stand-in
// (soft-passkey.int.ts). Why this test: Supabase's passkeys are new, and an update of theirs must fail here, not on a
// customer's phone.
// Opt-in, because it makes real accounts on the hosted project and counts toward its 30 sign-ups an hour per address: run
// with FASOLYA_PASSKEY_TEST=1 and the development project's NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY.
// The passkey part also needs the project's passkeys on (cloud/functions/README.md, customer-signup); it says so and is
// skipped when they are off.
import { test, after } from "node:test";
import assert from "node:assert/strict";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { errorCode } from "../errors.ts";
import { isStandIn, listPasskeys, passkeyError, removePasskey, sendAddEmailCode, signInError } from "./passkey.ts";
import { SoftPasskey } from "./soft-passkey.int.ts";

const URL_ = process.env.NEXT_PUBLIC_SUPABASE_URL ?? "", KEY = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY ?? "";
const DEV_REF = "ujnhhywkyiucczmmgtto";   // the development project (sql_test/attack/run.sh): never production
const skip = process.env.FASOLYA_PASSKEY_TEST !== "1" ? "opt-in: set FASOLYA_PASSKEY_TEST=1 (it makes real accounts on the development project)"
  : !URL_.includes(DEV_REF) || !KEY ? "set NEXT_PUBLIC_SUPABASE_URL and NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY to the development project" : false;
const ORIGIN = "https://go.dev.fasolya.com";   // the development project's Face ID address (its copy of the customer app, 2026-12-21)
const code = (p: Promise<unknown>) => p.then(() => "OK", (e) => errorCode(passkeyError(e)));
const signInCode = (p: Promise<unknown>) => p.then(() => "OK", (e) => errorCode(signInError(e)));   // as the app reads a sign-in
const made: SupabaseClient[] = [];

const newClient = () => createClient(URL_, KEY, { auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false } });

/** A new account when the browser knows no passkey of ours, the cloud's half: the customer-signup function, then the session
 *  it hands back (startPasskeySignUp); the phone saves its passkey next, in the same tap (addPhone). */
async function signUp(): Promise<SupabaseClient> {
  const res = await fetch(`${URL_}/functions/v1/customer-signup`, { method: "POST",
    headers: { "Content-Type": "application/json", apikey: KEY, Origin: ORIGIN }, body: "{}" });
  const body = await res.json() as { access_token?: string; refresh_token?: string; code?: string };
  assert.equal(res.status, 200, `customer-signup answered ${res.status} ${body.code ?? ""}`);
  const client = newClient();
  const { error } = await client.auth.setSession({ access_token: body.access_token!, refresh_token: body.refresh_token! });
  assert.equal(error, null);
  made.push(client);
  return client;
}
/** A customer write, through the customer API as the app sends it (WHO LOGS A FAILED ACTION); answers the database's code. */
async function api(client: SupabaseClient, fn: string, args: Record<string, unknown> = {}) {
  const token = (await client.auth.getSession()).data.session!.access_token;
  const res = await fetch(`${URL_}/functions/v1/customer-api`, { method: "POST",
    headers: { "Content-Type": "application/json", apikey: KEY, Authorization: `Bearer ${token}` }, body: JSON.stringify({ fn, args }) });
  const body = await res.json() as { details?: string } & Record<string, unknown>;
  if (res.ok) return { ok: true as const, body };
  return { ok: false as const, code: (JSON.parse(body.details ?? "{}") as { code?: string }).code ?? `HTTP ${res.status}` };
}
const profile = async (client: SupabaseClient) => (await client.rpc("get_my_profile")).data as { name: string; email: string | null };

/** The phone saves a passkey for the signed-in account: Supabase's challenge, the phone's answer, Supabase's check. */
async function addPhone(client: SupabaseClient, phone: SoftPasskey) {
  const start = await client.auth.passkey.startRegistration();
  if (start.error) throw start.error;
  const done = await client.auth.passkey.verifyRegistration({ challengeId: start.data.challenge_id,
    credential: phone.create(start.data.options as never) as never });
  if (done.error) throw done.error;
  return done.data;
}
/** "Use Face ID or fingerprint" on a phone with no login: the phone answers Supabase's challenge with the passkey it keeps. */
async function signIn(phone: SoftPasskey, tamper = false) {
  const client = newClient();
  const start = await client.auth.passkey.startAuthentication();
  if (start.error) throw start.error;
  const done = await client.auth.passkey.verifyAuthentication({ challengeId: start.data.challenge_id,
    credential: phone.get(start.data.options as never, tamper) as never });
  if (done.error) throw done.error;
  return { client, session: done.data.session! };
}
/** The finger was not placed: the phone asks customer-signup to remove its own login (dropPasskeySignUp). */
async function cancel(token: string | null, body = '{"cancel":true}') {
  const res = await fetch(`${URL_}/functions/v1/customer-signup`, { method: "POST", body,
    headers: { "Content-Type": "application/json", apikey: KEY, Origin: ORIGIN, ...(token ? { Authorization: `Bearer ${token}` } : {}) } });
  return { status: res.status, body: await res.json() as { removed?: boolean; code?: string } };
}
const tokenOf = async (c: SupabaseClient) => (await c.auth.getSession()).data.session!.access_token;
async function passkeysOn() {
  const res = await fetch(`${URL_}/auth/v1/settings`, { headers: { apikey: KEY } });
  return ((await res.json()) as { passkeys_enabled?: boolean }).passkeys_enabled === true;
}

after(async () => {
  // every account a run made deletes itself, as a customer would; its login and passkeys go with it
  for (const c of made) await api(c, "delete_customer_account").catch(() => undefined);
});

test("a Face ID account has no email until added, never the stand-in address; its name and nickname are required", { skip }, async () => {
  const sara = await signUp();
  const login = (await sara.auth.getUser()).data.user!;
  assert.ok(isStandIn(login.email), "the login carries the stand-in address");
  assert.equal((await api(sara, "register_customer", { p_name: null, p_nickname: null })).code, "NAME_REQUIRED", "no account without a name (0291)");
  assert.equal((await api(sara, "register_customer", { p_name: "Sara Face", p_nickname: " " })).code, "NICKNAME_REQUIRED", "nor without a nickname");
  assert.equal(await profile(sara), null, "neither made an account");
  assert.equal((await api(sara, "register_customer", { p_name: "Sara Face", p_nickname: "Sara" })).ok, true, "the name step makes it");
  const me = await profile(sara);
  assert.equal(me.name, "Sara Face");
  assert.equal(me.email, null, "her account has no email");
  assert.equal((await api(sara, "set_my_customer_email")).code, "INVALID_VALUE", "no email to save before the code was typed");
  assert.equal(await code(sendAddEmailCode(sara, `x@${"passkey.fasolya.com"}`)), "INVALID_VALUE", "the stand-in is never added as an email");
  const gone = await api(sara, "delete_customer_account");
  assert.deepEqual(gone.ok && gone.body, { deleted: true, delete_login: true }, "deleting the account deletes its login");
  assert.notEqual((await sara.auth.getUser()).error, null, "the login is gone");
});

test("Sara signs in with Face ID, adds her second phone, removes it, never her last way in", { skip }, async (t) => {
  if (!(await passkeysOn())) return t.skip("the development project has passkeys off (Authentication > Passkeys)");
  const iphone = new SoftPasskey(ORIGIN), android = new SoftPasskey(ORIGIN);
  const sara = await signUp();
  const id = (await sara.auth.getUser()).data.user!.id;
  await addPhone(sara, iphone);
  assert.equal((await api(sara, "register_customer", { p_name: "Sara Face", p_nickname: "Sara" })).ok, true);
  const first = await listPasskeys(sara);
  assert.equal(first.length, 1, "one passkey after sign-up");

  // the only way in, with no email: removing it is refused (LAST_SIGN_IN), and it is still there
  assert.equal(await code(removePasskey(sara, first[0].id, false)), "LAST_SIGN_IN");
  assert.equal((await listPasskeys(sara)).length, 1);

  // the iPhone signs in again: the same account, its stand-in address still never shown
  const again = await signIn(iphone);
  assert.equal(again.session.user.id, id, "the passkey opens Sara's own account");
  assert.equal((await profile(again.client)).email, null);

  // her Android phone: a second passkey; then she removes it, and it opens nothing any more
  await addPhone(again.client, android);
  const both = await listPasskeys(again.client);
  assert.equal(both.length, 2, "both phones are kept");
  const androidKey = both.find((k) => k.id !== first[0].id)!;
  assert.equal(await code(removePasskey(again.client, androidKey.id, false)), "OK", "with another passkey left, one may go");
  assert.equal((await listPasskeys(again.client)).length, 1);
  assert.equal(await signInCode(signIn(android)), "PASSKEY_NOT_FOUND", "a removed passkey opens nothing");

  // a forged answer (the signature does not match the key Supabase keeps) is refused; Supabase answers it as a removed one
  assert.equal(await signInCode(signIn(iphone, true)), "PASSKEY_NOT_FOUND");
  made.push(again.client);
});

test("Omar closes Face ID: the login just made is removed at once; with its passkey saved it is kept", { skip }, async (t) => {
  const omar = await signUp();
  const token = await tokenOf(omar);
  assert.equal((await cancel(null)).status, 401, "no session: nothing removed");
  assert.equal((await cancel(token, '{"cancel":"yes"}')).body.code, "INVALID_VALUE", "anything but the one question is refused");
  assert.deepEqual(await cancel(token), { status: 200, body: { removed: true } }, "no passkey, no account: removed");
  assert.notEqual((await omar.auth.getUser()).error, null, "nobody can sign in to it any more");
  assert.equal((await cancel(token)).status, 401, "asked again: it is already gone");

  if (!(await passkeysOn())) return t.skip("the development project has passkeys off (Authentication > Passkeys)");
  // the finger was placed but the app never heard (the answer was lost): the cancel keeps it, and its next sign-in makes the account
  const phone = new SoftPasskey(ORIGIN);
  const lana = await signUp();
  await addPhone(lana, phone);
  assert.deepEqual(await cancel(await tokenOf(lana)), { status: 200, body: { removed: false } }, "a saved passkey is kept");
  const back = await signIn(phone);
  assert.equal((await api(back.client, "register_customer", { p_name: "Lana Face", p_nickname: "Lana" })).ok, true);
  made.push(back.client);
  // a customer's account is never removed by a cancel either
  assert.deepEqual(await cancel(back.session.access_token), { status: 200, body: { removed: false } }, "an account is kept");
});
