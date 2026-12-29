// shared/services/supabase/customer.ts — the customer app's services on the cloud (Supabase). Reads go straight to the
// database as the customer's own login (its RLS and functions decide what they see); every write goes through the
// customer cloud API (cloud/functions/customer-api), which runs it as the same login and logs a failure for the
// developer (WHO LOGS A FAILED ACTION). Both give up after 10 seconds (TIMEOUT) and answer with the database's own code.
import { createClient, type SupabaseClient, type Session } from "@supabase/supabase-js";
import type { AccountService, Chat, Currency, OnlinePayment, PayMethod, CustomerAuth, CustomerServices, CustomerSession, Dish, Line, MyOrders, OrdersService, Place, PlaceInfo, PlacePageService, PlaceRef,
  PlacesService, Profile, ProfileService, SearchListing, SignInService, TableService, Visit } from "../customer.ts";
import { CHAT_PAGE } from "../customer.ts";
import { DbError, errorCode, heardNoAnswer, withTimeout } from "../errors.ts";

/** A table's join code as the database makes it (join_token, a uuid), in any letter case. */
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
import { toDbError } from "./errors.ts";
import { watchTables } from "./live.ts";
import { keepEmailLanguage, sendEmailCode, verifyEmailCode } from "./email-code.ts";
import { deviceLogin, leaveDevice } from "./device-login.ts";
import { addPasskey, confirmAddEmailCode, dropPasskeySignUp, forgetAfter, forgetPasskey, installedApp, isStandIn, listPasskeys, newAccountAfter,
  passkeyRemembered, passkeySupported, rememberPasskey, removePasskey, sendAddEmailCode, signInFirst, signInWithPasskey,
  startPasskeySignUp } from "./passkey.ts";
import { newRequestKey } from "../request-key.ts";
import { supabasePush } from "./push.ts";
import { browserKeyStore, lock, myKeys, open as openMessage, publicText, safetyCode, type KeyStore } from "../chat-lock.ts";

/** Runs one customer write through the cloud API, as the signed-in customer. */
type Api = <R = Record<string, unknown>>(fn: string, args?: Record<string, unknown>) => Promise<R>;

function customerApi(client: SupabaseClient, functionsUrl: string, publishableKey: string, onGone: () => void): Api {
  return async (fn, args = {}) => {
    const token = (await deviceLogin(client))?.access_token;
    if (!token) { onGone(); throw new DbError("LOGIN_AGAIN"); }
    let res: Response;
    try {
      res = await withTimeout(fetch(`${functionsUrl}/customer-api`, { method: "POST",
        headers: { "Content-Type": "application/json", apikey: publishableKey, Authorization: `Bearer ${token}` },
        body: JSON.stringify({ fn, args }) }));
    } catch (e) { if (!(e instanceof DbError)) heardNoAnswer(); throw e instanceof DbError ? e : new DbError("OFFLINE"); }
    const body = await res.json().catch(() => null);
    if (!res.ok) {
      let err: DbError;
      if (res.status === 401) {
        const parsed = body ? toDbError(body) : null;
        err = parsed && parsed.code !== "UNKNOWN" ? parsed : new DbError("LOGIN_AGAIN");
      } else if (res.status >= 500) {
        const parsed = body ? toDbError(body) : null;
        // 5xx already reached customer-api; never misclassify a server message mentioning "fetch" as OFFLINE
        err = parsed && parsed.code !== "UNKNOWN" && parsed.code !== "OFFLINE" ? parsed : new DbError("UNKNOWN", `customer-api ${res.status}`);
      } else {
        err = toDbError(body);
      }
      if (err.code === "LOGIN_AGAIN") onGone();
      throw err;
    }
    return body as never;
  };
}

/** The customer's account as the database gives it (get_my_profile), or null before the name step. */
function profileFrom(row: Record<string, unknown> | null): Profile | null {
  if (!row || !row.id) return null;
  const mode = row.color_mode === "light" || row.color_mode === "dark" ? row.color_mode : "system";
  const language = ["en", "ar", "syr", "ku"].includes(row.language as string) ? row.language as Profile["language"] : null;
  const photo = row.photo_choice === "own" || row.photo_choice === "none" ? row.photo_choice : "default";
  return { id: String(row.id), name: String(row.name ?? ""), email: String(row.email ?? ""),
    nickname: (row.nickname as string | null) ?? null, colorMode: mode, language,
    photoChoice: photo, photoPath: (row.photo_path as string | null) ?? null, enableChat: row.enable_chat !== false };
}

/** `pushKey`: the VAPID public key the cloud's push sender signs with (public), or none: then push shows as unsupported.
 *  `keys`: where this phone keeps its chat key (the browser's IndexedDB; chat-lock.ts). */
export function supabaseCustomerServices(url: string, publishableKey: string, pushKey?: string, keys: KeyStore = browserKeyStore()): CustomerServices {
  const client = createClient(url, publishableKey, { auth: { persistSession: true, autoRefreshToken: true } });
  const listeners = new Set<(s: CustomerSession | null) => void>();
  const tell = (s: CustomerSession | null) => listeners.forEach((l) => l(s));
  const onGone = () => { void leaveDevice(client).catch(() => undefined); tell(null); };
  const gone = (e: unknown): never => { if (errorCode(e) === "LOGIN_AGAIN") onGone(); throw e; };
  const api = customerApi(client, `${url}/functions/v1`, publishableKey, onGone);
  // the payment-gateway cloud function (ONLINE PAYMENT GATEWAY RULE): it asks the provider before it answers, so 25 seconds
  const gateway = async <R,>(body: Record<string, unknown>): Promise<R> => {
    const token = (await deviceLogin(client))?.access_token;
    if (!token) throw gone(new DbError("LOGIN_AGAIN"));
    let res: Response;
    try {
      res = await withTimeout(fetch(`${url}/functions/v1/payment-gateway`, { method: "POST",
        headers: { "Content-Type": "application/json", apikey: publishableKey, Authorization: `Bearer ${token}` }, body: JSON.stringify(body) }), 25_000);
    } catch (e) { if (!(e instanceof DbError)) heardNoAnswer(); throw e instanceof DbError ? e : new DbError("OFFLINE"); }
    const answer = await res.json().catch(() => null) as ({ code?: string } & R) | null;
    if (!res.ok) throw gone(new DbError(typeof answer?.code === "string" ? answer.code : res.status === 401 ? "LOGIN_AGAIN" : res.status >= 500 ? "PAYMENTS_UNAVAILABLE" : "UNKNOWN"));
    return answer as R;
  };
  /** A chat's keys as this phone needs them (CHAT ENCRYPTION RULE): this phone's key pair, its public half, and the other
   *  phone's public half (null until it has one). When the key saved for this account on the chat is not this phone's, this
   *  phone's goes on it (set_chat_key): new messages are then for this phone, older ones stay with the other device. */
  const chatKeys = async (idBusiness: number, idChat: number) => {
    const me = (await deviceLogin(client))?.user.id;
    if (!me) throw gone(new DbError("LOGIN_AGAIN"));
    const pair = await myKeys(keys, me), mine = await publicText(pair);
    const [c] = await rows<Record<string, unknown>[]>(client.from("customer_chat")
      .select("id_customer_requester, requester_key, receiver_key").eq("id_business", idBusiness).eq("id", idChat));
    if (!c) throw new DbError("NOT_FOUND");
    const asker = c.id_customer_requester === me;
    const saved = (asker ? c.requester_key : c.receiver_key) as string | null;
    if (saved !== mine) await api("set_chat_key", { p_id_business: idBusiness, p_id_customer_chat: idChat, p_public_key: mine });
    return { me, pair, mine, theirs: ((asker ? c.receiver_key : c.requester_key) as string | null) ?? null };
  };

  /** `allowDeleted`: true right after fresh login (verifyCode / continueWithPasskey) so an owner who deleted their customer
   *  account while keeping their auth login (ONE LOGIN TWO APPS RULE) reaches the name step and reopens via register_customer. */
  const read = async (session: Session | null, allowDeleted = false): Promise<CustomerSession | null> => {
    if (!session) return null;
    const email = session.user.email ?? "";
    const { data, error } = await withTimeout(Promise.resolve(client.rpc("get_my_profile")));
    if (error) {
      const err = toDbError(error);
      if (allowDeleted && err.code === "CUSTOMER_INACTIVE") return { email: isStandIn(email) ? "" : email, profile: null };
      throw gone(err);
    }
    const profile = profileFrom(data as Record<string, unknown> | null);
    await keepEmailLanguage(client, session, profile?.language);   // the code emails follow the account's language
    return { email: isStandIn(email) ? "" : email, profile };   // a Face ID account's stand-in is never shown
  };

  /** Signed in with a passkey: who it is, with the account when the name step was done (profileComplete); otherwise the
   *  login page asks the name and nickname (0291, owner 2026-12-12: never an account without them). */
  const accountOf = async (): Promise<CustomerSession> => {
    const s = await read(await deviceLogin(client), true);
    if (!s) throw new DbError("PASSKEY_FAILED", "no session after the passkey");
    tell(s);
    return s;
  };

  const auth: CustomerAuth = {
    async current() { return read(await deviceLogin(client)); },
    async sendCode(email, language) {
      await sendEmailCode(client, email, typeof window === "undefined" ? undefined : `${window.location.origin}/login`, language);
    },
    async verifyCode(email, code) {
      const s = await read(await verifyEmailCode(client, email, code), true);
      if (!s) throw new DbError("WRONG_CODE");
      tell(s);
      return s;
    },
    async register(name, nickname) {
      await api("register_customer", { p_name: name.trim(), p_nickname: nickname.trim() });
      const s = await auth.current();
      if (!s?.profile) throw new DbError("UNKNOWN", "register_customer returned no account");
      tell(s);
      return s.profile;
    },
    passkeySupported,
    async continueWithPasskey() {
      if (!passkeySupported()) throw new DbError("PASSKEY_UNSUPPORTED");
      const known = passkeyRemembered();
      if (signInFirst(known, installedApp())) {
        try {
          await signInWithPasskey(client);
          rememberPasskey();
          return await accountOf();
        } catch (e) {
          if (errorCode(e) === "PASSKEY_NOT_FOUND") forgetPasskey();   // it opens nothing: the next tap makes a new account
          if (!newAccountAfter(errorCode(e))) throw e;   // closed: a new account in the same tap
        }
      }
      // a new account: kept only once the finger saved its passkey (owner, 2026-12-12)
      await startPasskeySignUp(client, `${url}/functions/v1`, publishableKey);
      try { await addPasskey(client); }
      catch (e) {
        await auth.dropPasskeySignUp();
        if (forgetAfter(known, errorCode(e))) forgetPasskey();   // both closed: the next tap goes straight to a new account
        throw e;
      }
      return accountOf();
    },
    async dropPasskeySignUp() { await dropPasskeySignUp(client, `${url}/functions/v1`, publishableKey); tell(null); },
    async hasPasskey() { try { return (await listPasskeys(client)).length > 0; } catch (e) { throw gone(e); } },
    async signOut() { await leaveDevice(client); tell(null); },   // this device only, also with no internet
    onChange(listener) {
      listeners.add(listener);
      const { data } = client.auth.onAuthStateChange((event) => { if (event === "SIGNED_OUT") listener(null); });
      return () => { listeners.delete(listener); data.subscription.unsubscribe(); };
    },
  };

  const signIn: SignInService = {
    passkeys: () => listPasskeys(client).catch(gone),
    addPasskey: () => addPasskey(client).catch(gone),
    removePasskey: (id, hasEmail) => removePasskey(client, id, hasEmail).catch(gone),
    async sendEmailCode(email, language) {
      // a Face ID account that never chose a language: the code comes in the one on screen, not in Arabic
      const s = await deviceLogin(client);
      if (!s?.user.user_metadata?.language) await keepEmailLanguage(client, s, language);
      await sendAddEmailCode(client, email).catch(gone);
    },
    async confirmEmailCode(email, code) {
      await confirmAddEmailCode(client, email, code).catch(gone);
      await api("set_my_customer_email");
      const s = await auth.current();
      if (!s?.profile) throw new DbError("NOT_FOUND", "no account after adding the email");
      tell(s);
      return s.profile;
    },
  };

  const profile: ProfileService = {
    async update(p) {
      await api("update_my_profile", { p_name: p.name, p_nickname: p.nickname, p_theme_id: null, p_color_mode: p.colorMode });   // p_theme_id: not saved since 0197, kept for older apps
    },
    async setLanguage(language) {
      await api("set_my_customer_language", { p_language: language });
      await keepEmailLanguage(client, await deviceLogin(client), language);
    },
  };

  const call = async <R,>(fn: string, args: Record<string, unknown> = {}): Promise<R> => {
    const { data, error } = await withTimeout(Promise.resolve(client.rpc(fn, args)));
    if (error) throw gone(toDbError(error));
    return data as R;
  };

  const places: PlacesService = {
    async search(q) {
      const r = await call<{ results: Record<string, unknown>[]; has_more: boolean }>("search_businesses", {
        p_text: q.text.trim() || null, p_type: q.type || null, p_id_city: null,
        p_latitude: q.near?.latitude ?? null, p_longitude: q.near?.longitude ?? null, p_offset: q.offset });
      return { results: (r?.results ?? []).map(placeFrom), hasMore: !!r?.has_more };
    },
    async pin(idBusiness, on) { await api(on ? "add_favourite_business" : "remove_favourite_business", { p_id_business: idBusiness }); },
  };

  const place: PlacePageService = {
    async get(slug) {
      const r = await call<Record<string, unknown> | null>("get_business", { p_organization_slug: slug });
      return r ? placeInfoFrom(slug, r) : null;
    },
    async menu(idBusiness) { return (await call<Record<string, unknown>[]>("get_menu", { p_id_business: idBusiness }) ?? []).map(dishFrom); },
    async seat() {
      const r = await call<Record<string, unknown> | null>("get_my_seat");
      return r ? { idBusiness: Number(r.id_business), slug: String(r.slug), name: String(r.name), type: String(r.type),
        place: (r.place as string | null) ?? null, since: String(r.since) } : null;
    },
    async photos(paths) {
      // each at its public address, which never ends (the bucket is public to read, 0224); get_menu lists only uploaded photos
      return Object.fromEntries(paths.map((p) => [p, client.storage.from("products").getPublicUrl(p).data.publicUrl]));
    },
    async checkout(key, idBusiness, lines, type, contact = null, location = null) {
      const r = await api<{ order_group: string }>("checkout_order", { p_request_key: key, p_id_business: idBusiness,
        p_lines: lines.map((l) => ({ id_product: l.idProduct, quantity: l.quantity, note: l.note ?? null })), p_order_type: type,
        p_id_contact: contact, p_id_customer_location: location });
      return r.order_group;
    },
  };

  const rows = async <R,>(q: PromiseLike<{ data: unknown; error: unknown }>): Promise<R> => {
    const { data, error } = await withTimeout(Promise.resolve(q));
    if (error) gone(toDbError(error as never));
    return data as R;
  };

  const orders: OrdersService = {
    async mine() { return myOrdersFrom(await call<Record<string, unknown>>("list_my_orders")); },
    async cancel(idBusiness, group) { await api("cancel_pending_order", { p_id_business: idBusiness, p_order_group: group }); },
    async restore(idBusiness, group) { await api("restore_cancelled_order", { p_id_business: idBusiness, p_order_group: group }); },
    async visits(offset, filter) {
      const r = await call<{ visits: Record<string, unknown>[]; has_more: boolean }>("list_my_visits",
        { p_offset: offset, p_status: filter?.status ?? "all", p_from: filter?.from ?? null, p_to: filter?.to ?? null });
      return { visits: (r?.visits ?? []).map(visitFrom), hasMore: !!r?.has_more };
    },
  };

  const account: AccountService = {
    async contacts() {
      return (await rows<{ id: number; phone_number: string }[]>(client.from("customer_contact").select("id, phone_number").order("id")))
        .map((c) => ({ id: Number(c.id), phone: c.phone_number }));
    },
    async addContact(phone) { await api("add_contact", { p_phone_number: phone.trim() }); },
    async removeContact(id) { await api("remove_contact", { p_id: id }); },
    async addresses() {
      const r = await rows<Record<string, unknown>[]>(client.from("customer_location")
        .select("id, id_city, street, unit_number, city:city(name_en, name_ar, name_syr, name_ku)").order("id"));
      return r.map((a) => {
        const c = a.city as Record<string, string> | null;
        return { id: Number(a.id), idCity: a.id_city == null ? null : Number(a.id_city), street: (a.street as string | null) ?? null,
          unit: (a.unit_number as string | null) ?? null, city: c ? { en: c.name_en, ar: c.name_ar, syr: c.name_syr, ku: c.name_ku } : null };
      });
    },
    async cities(text) {
      const t = text.trim().replace(/[%_,()]/g, "");
      let q = client.from("city").select("id, name_en, name_ar, name_syr, name_ku, province_en, province_ar, province_syr, province_ku")
        .order("population", { ascending: false }).limit(20);
      if (t) q = q.or(`name_en.ilike.%${t}%,name_ar.ilike.%${t}%,name_syr.ilike.%${t}%,name_ku.ilike.%${t}%`);
      return (await rows<Record<string, string>[]>(q)).map((c) => ({ id: Number(c.id),
        name: { en: c.name_en, ar: c.name_ar, syr: c.name_syr, ku: c.name_ku },
        province: { en: c.province_en, ar: c.province_ar, syr: c.province_syr, ku: c.province_ku } }));
    },
    async addAddress(idCity, street, unit) { await api("add_location", { p_id_city: idCity, p_street: street.trim(), p_unit_number: unit.trim() || null }); },
    async removeAddress(id) { await api("remove_location", { p_id: id }); },
    async debts() {
      return ((await call<Record<string, unknown>[]>("list_my_debts")) ?? []).map((d) => ({ id: Number(d.id), idBusiness: Number(d.id_business),
        placeName: String(d.business_name ?? ""), amount: Number(d.amount ?? 0), stillOwed: Number(d.still_owed ?? 0),
        currency: currencyFrom(d.currency as Record<string, unknown>), status: d.status as "pending", createdAt: String(d.created_at),
        payMethods: (d.pay_methods as PayMethod[]) ?? [] }));
    },
    async answerDebt(d, confirm) { await api("answer_debt", { p_id_business: d.idBusiness, p_id_debt_confirmation: d.id, p_confirm: confirm }); },
    async payDebt(d, amount, requestKey, language, method) {
      const r = await gateway<{ redirect_url: string }>({ action: "start_debt", idBusiness: d.idBusiness, idDebt: d.id, amount, requestKey, language,
        provider: method });
      return { redirectUrl: r.redirect_url };
    },
    async debtRequests() {
      return ((await call<Record<string, unknown>[]>("list_my_debt_requests")) ?? []).map((d) => ({ id: Number(d.id), idBusiness: Number(d.id_business),
        placeName: String(d.business ?? ""), slug: String(d.slug ?? ""), amount: Number(d.amount ?? 0),
        currency: currencyFrom({ code: d.currency }), askedAt: String(d.asked_at) }));
    },
    async answerDebtRequest(d, confirm, idContact) {
      await api("answer_debt_request", { p_id_business: d.idBusiness, p_id_debt_request: d.id, p_confirm: confirm, p_id_customer_contact: confirm ? idContact : null });
    },
    async blocks() { return ((await call<{ id: number; nickname: string }[]>("list_my_blocks")) ?? []).map((b) => ({ id: Number(b.id), nickname: b.nickname })); },
    async unblock(id) { await api("unblock_customer", { p_id_customer_block: id }); },
    async setChat(on) { await api("set_enable_chat", { p_on: on }); },
    async setPhoto(choice, file) {
      if (choice === "own" && !file) throw new DbError("INVALID_VALUE");
      // read before anything is uploaded (2026-12-23): when this read fails, no file is left behind. Why: it came after the
      // upload, outside the try that removes a refused file. Example: Lana's photo reached the bucket, reading her account
      // timed out, customer.photo_path still named the old one, and the new file stayed there with nothing to remove it.
      const old = (await auth.current())?.profile?.photoPath ?? null;
      let path: string | null = null;
      if (choice === "own" && file) {
        const me = (await deviceLogin(client))?.user.id;
        if (!me) throw gone(new DbError("LOGIN_AGAIN"));
        path = `${me}/${newRequestKey()}.webp`;
        const up = await withTimeout(client.storage.from("customer-photos").upload(path, file, { contentType: "image/webp", upsert: false }), 30_000);
        if (up.error) { const err = toDbError(up.error); throw gone(err.code === "UNKNOWN" ? new DbError("UPLOAD_FAILED", up.error.message) : err); }
      }
      try { await api("set_my_photo", { p_choice: choice, p_path: path }); }
      catch (e) { if (path) void client.storage.from("customer-photos").remove([path]); throw e; }   // the file goes again if it was refused
      if (old && old !== path) void client.storage.from("customer-photos").remove([old]);   // the old photo is no longer theirs to keep
      return { photoChoice: choice, photoPath: path };
    },
    async photoUrl(path) {
      const { data } = await withTimeout(client.storage.from("customer-photos").createSignedUrl(path, 3600));
      return data?.signedUrl ?? null;
    },
    async deleteAccount() {
      await api("delete_customer_account");
      forgetPasskey();   // its passkey opens nothing now: the next tap makes a new account
      await withTimeout(client.auth.signOut()).catch(() => undefined);   // every device: the account is gone
      await auth.signOut();   // and this one even when the cloud did not answer
    },
  };

  const table: TableService = {
    async join(idBusiness, idReservation, token) {
      // a QR code read in part, or a link mistyped, is a wrong code, not "something went wrong": the database would refuse
      // a code that is not a uuid's shape before join_reservation could say NOT_FOUND (CLEAR ERRORS)
      if (!Number.isSafeInteger(idReservation) || !UUID.test(token)) throw new DbError("NOT_FOUND");
      await api("join_reservation", { p_id_business: idBusiness, p_id_reservation: idReservation, p_join_token: token });
    },
    async bill(idBusiness) {
      const r = await call<Record<string, unknown> | null>("get_my_bill", { p_id_business: idBusiness });
      return r ? { idReservation: Number(r.id_reservation), joinToken: String(r.join_token), table: (r.place as string | null) ?? null, since: String(r.since),
        askedAt: (r.bill_requested_at as string | null) ?? null, total: Number(r.final_total ?? r.total ?? 0), paid: Number(r.paid ?? 0),
        myTotal: Number(r.my_total ?? 0),
        lines: ((r.lines as Record<string, unknown>[]) ?? []).map((l) => ({ idProduct: Number(l.id_product), quantity: Number(l.quantity),
          price: Number(l.price ?? 0), mine: l.mine === true })),
        payOnline: r.pay_online === true,
        payMethods: Array.isArray(r.pay_methods) ? (r.pay_methods as PayMethod[]) : [],
        online: ((r.online as Record<string, unknown>[]) ?? []).map((o) => ({ id: Number(o.id), amount: Number(o.amount),
          status: String(o.status) as OnlinePayment["status"], at: String(o.paid_at ?? o.created_at) })),
        payAmounts: amounts(r.pay_amounts) } : null;
    },
    async payOnline(idBusiness, choice, amount, requestKey, language, method) {
      const r = await gateway<{ redirect_url: string }>({ action: "start", idBusiness, choice, amount: choice === "custom" ? amount : null, requestKey, language,
        provider: method });
      return { redirectUrl: r.redirect_url };
    },
    async confirmOnline(idBusiness, id) { return await gateway<{ status: string; overpaid?: boolean }>({ action: "confirm", idBusiness, id }); },
    async askForBill(idBusiness) { await api("ask_for_bill", { p_id_business: idBusiness }); },
    async leave(idBusiness) { await api("leave_table", { p_id_business: idBusiness }); },
    async wishes(idBusiness) {
      return ((await call<Record<string, unknown>[]>("list_gift_wishes", { p_id_business: idBusiness })) ?? []).map((w) => ({ id: Number(w.id),
        nickname: String(w.nickname), idProduct: Number(w.id_product), table: w.table_number == null ? null : String(w.table_number) }));
    },
    async makeWish(idBusiness, idProduct) { await api("create_gift_wish", { p_id_business: idBusiness, p_id_product: idProduct }); },
    async gift(idBusiness, idWish) { await api("gift_wish", { p_id_business: idBusiness, p_id_wish: idWish }); },
    async people(idBusiness) {
      return ((await call<Record<string, unknown>[]>("list_people_here", { p_id_business: idBusiness })) ?? []).map((p) => ({ idJoin: Number(p.id_join_table),
        nickname: String(p.nickname), table: p.table_number == null ? null : String(p.table_number) }));
    },
    async chats(idBusiness) { return ((await call<Record<string, unknown>[]>("list_my_chats", { p_id_business: idBusiness })) ?? []).map(chatFrom); },
    async askToChat(idBusiness, idJoin) {
      const r = await api<{ id?: number }>("request_chat", { p_id_business: idBusiness, p_id_join_table: idJoin });
      if (r?.id) await chatKeys(idBusiness, Number(r.id));   // this phone's key is on the request from the start
    },
    async answerChat(idBusiness, idChat, accept) {
      await api("answer_chat", { p_id_business: idBusiness, p_id_customer_chat: idChat, p_accept: accept });
      if (accept) await chatKeys(idBusiness, idChat);
    },
    async block(idBusiness, idJoin, idChat) { await api("block_customer", { p_id_business: idBusiness, p_id_join_table: idJoin, p_id_customer_chat: idChat }); },
    async messages(idBusiness, idChat, from = {}) {
      const c = await chatKeys(idBusiness, idChat);
      let q = client.from("customer_chat_message")
        .select("id, id_customer_sender, ciphertext, iv, sender_key, receiver_key, created_at").eq("id_business", idBusiness)
        .eq("id_customer_chat", idChat);
      if (from.before !== undefined) q = q.lt("id", from.before);
      if (from.after !== undefined) q = q.gt("id", from.after);
      // newest first, one more than a page: the extra one only says whether more come before (CHAT_PAGE)
      const got = await rows<Record<string, unknown>[]>(q.order("id", { ascending: false }).limit(CHAT_PAGE + 1));
      const r = got.slice(0, CHAT_PAGE).reverse();
      const messages = await Promise.all(r.map(async (m) => ({ id: Number(m.id), mine: m.id_customer_sender === c.me, at: String(m.created_at),
        body: m.ciphertext == null ? null : await openMessage(c.pair, c.mine, idChat, { ciphertext: String(m.ciphertext), iv: String(m.iv),
          senderKey: String(m.sender_key), receiverKey: String(m.receiver_key) }) })));
      return { messages, more: got.length > CHAT_PAGE, code: c.theirs ? await safetyCode(c.mine, c.theirs) : null };
    },
    async send(idBusiness, idChat, body) {
      const c = await chatKeys(idBusiness, idChat);
      if (!c.theirs) throw new DbError("CHAT_KEY_MISSING", "the other phone has no key on this chat yet");
      const locked = await lock(c.pair, c.theirs, idChat, body);
      await api("send_chat_message", { p_id_business: idBusiness, p_id_customer_chat: idChat, p_ciphertext: locked.ciphertext, p_iv: locked.iv });
    },
    watch(idBusiness, onChange) {
      // uses watchTables so the login is sent before joining and a server-closed channel rejoins and resyncs
      return watchTables(client, `table-${idBusiness}`, ["customer_chat_message", "customer_chat"], onChange, 5_000, `id_business=eq.${idBusiness}`);
    },
  };

  return { auth, signIn, profile, places, place, orders, account, table, push: supabasePush(client, "customer", pushKey, onGone) };
}

const words = (v: unknown) => (v ?? null) as Line["product"];

function placeRefFrom(b: Record<string, unknown>): PlaceRef {
  return { id: Number(b.id), slug: String(b.slug), name: String(b.name), currency: currencyFrom(b.currency as Record<string, unknown>) };
}

/** list_my_orders: the waiting lines grouped per checkout (order_group), the approved orders, and the places. */
function myOrdersFrom(r: Record<string, unknown> | null): MyOrders {
  const groups = new Map<string, MyOrders["waiting"][number]>();
  for (const w of ((r?.waiting as Record<string, unknown>[]) ?? [])) {
    const key = String(w.order_group);
    const g = groups.get(key) ?? { idBusiness: Number(w.id_business), group: key, type: w.order_type as "on_site", lines: [], status: w.status as "pending",
      rejectedReason: (w.rejected_reason as string | null) ?? null, isGiftWish: !!w.is_gift_wish, createdAt: String(w.created_at), ids: [],
      gifted: !!w.gifted, gifterTable: w.gifter_table == null ? null : String(w.gifter_table) };
    g.lines.push({ product: words(w.product), quantity: Number(w.quantity), price: Number(w.price_shown ?? 0), note: (w.note as string | null) ?? null });
    g.ids.push(Number(w.id));
    groups.set(key, g);
  }
  return {
    waiting: [...groups.values()],
    tracking: ((r?.tracking as Record<string, unknown>[]) ?? []).map((t) => ({ idBusiness: Number(t.id_business), id: Number(t.id),
      group: (t.order_group as string | null) ?? null,
      idReservation: Number(t.id_reservation), type: t.order_type as "takeaway", status: t.status as "preparing", createdAt: String(t.created_at),
      total: Number(t.final_total ?? 0), lines: ((t.lines as Record<string, unknown>[]) ?? []).map((l) => ({ product: words(l.product),
        quantity: Number(l.quantity), price: Number(l.price ?? 0), note: (l.note as string | null) ?? null })) })),
    places: ((r?.businesses as Record<string, unknown>[]) ?? []).map(placeRefFrom),
  };
}

function visitFrom(v: Record<string, unknown>): Visit {
  return { place: placeRefFrom({ id: v.id_business, slug: v.slug, name: v.name, currency: v.currency }), idReservation: Number(v.id_reservation),
    closedAt: String(v.closed_at), type: v.order_type as "on_site", table: (v.place as string | null) ?? null, total: Number(v.final_total ?? 0),
    lines: ((v.lines as Record<string, unknown>[]) ?? []).map((l) => ({ product: words(l.product), quantity: Number(l.quantity), price: Number(l.price ?? 0) })),
    myDebt: Number(v.my_debt ?? 0), myOwed: Number(v.my_owed ?? 0) };
}

function chatFrom(c: Record<string, unknown>): Chat {
  return { id: Number(c.id), status: c.status as "requested", askedByMe: !!c.asked_by_me, idJoin: Number(c.id_join_table), nickname: String(c.nickname),
    table: c.table_number == null ? null : String(c.table_number) };
}

function currencyFrom(c: Record<string, unknown> | null | undefined): Currency {
  return { code: String(c?.code ?? ""), symbol: String(c?.symbol ?? "") };
}

function placeInfoFrom(slug: string, r: Record<string, unknown>): PlaceInfo {
  const city = (r.location as { city?: Record<string, string> } | null)?.city;
  return { id: Number(r.id), slug, name: String(r.name), type: String(r.type), isClosed: !!r.is_closed, takesOrders: !!r.takes_orders,
    city: city ? { en: city.name_en, ar: city.name_ar, syr: city.name_syr, ku: city.name_ku } : null,
    currency: currencyFrom(r.currency as Record<string, unknown> | null), inSearch: r.in_search === true };
}

/** One place, read on the customer app's server for a shared link's preview (go.fasolya.com/<slug> on WhatsApp): a
 *  visitor's read (get_business allows anon, BUSINESS DIRECTORY RULE), no session kept, at most `ms` so the preview never
 *  holds the page up. Why on the server: a link reader never runs the page's script, so only the server can name the place. */
export async function readPlace(url: string, publishableKey: string, slug: string, ms = 3_000): Promise<PlaceInfo | null> {
  const client = createClient(url, publishableKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data, error } = await withTimeout(Promise.resolve(client.rpc("get_business", { p_organization_slug: slug })), ms);
  if (error) throw toDbError(error);
  return data ? placeInfoFrom(slug, data as Record<string, unknown>) : null;
}

/** The places whose owners let search engines show them, for the sitemap (go.fasolya.com/sitemap.xml): a visitor's read
 *  (list_search_listings allows anon only, SEARCH LISTING RULE), no session kept, at most `ms`. */
export async function readSearchListings(url: string, publishableKey: string, ms = 10_000): Promise<SearchListing[]> {
  const client = createClient(url, publishableKey, { auth: { persistSession: false, autoRefreshToken: false } });
  const { data, error } = await withTimeout(Promise.resolve(client.rpc("list_search_listings")), ms);
  if (error) throw toDbError(error);
  return ((data ?? []) as { slug: string; updated_at: string }[]).map((r) => ({ slug: r.slug, updatedAt: r.updated_at }));
}

function dishFrom(d: Record<string, unknown>): Dish {
  return { id: Number(d.id), idSection: Number(d.id_menu), section: d.section as Dish["section"], name: d.name as Dish["name"],
    description: (d.description as Dish["description"]) ?? null, price: Number(d.price ?? 0), available: d.available !== false,
    photos: (d.photos as string[] | null) ?? [] };
}

/** A place as search_businesses gives it. */
function placeFrom(r: Record<string, unknown>): Place {
  const city = (r.location as { city?: Record<string, string> } | null)?.city;
  return { id: Number(r.id), slug: String(r.slug), name: String(r.name), type: String(r.type), takesOrders: !!r.takes_orders,
    pinned: !!r.is_favourite, distanceKm: r.distance_km == null ? null : Number(r.distance_km),
    city: city ? { en: city.name_en, ar: city.name_ar, syr: city.name_syr, ku: city.name_ku } : null };
}

/** get_my_bill's pay_amounts (0339): what each Pay online choice charges, as the database counts it. */
function amounts(v: unknown): { pending: number; left: number; mine: number } | null {
  if (!v || typeof v !== "object") return null;
  const a = v as Record<string, unknown>;
  return { pending: Number(a.pending ?? 0), left: Number(a.left ?? 0), mine: Number(a.mine ?? 0) };
}
