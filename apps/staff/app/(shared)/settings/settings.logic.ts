// apps/staff/app/(shared)/settings/settings.logic.ts — the Settings page's state and actions, as designed in
// parked/apple-design/studio.html: the business's currencies with each one's rate as a table sorted by the column tapped
// (the database does it: list_currencies, TABLE READ RULE), the currency picked (the first until one is tapped) with
// "Taken at the counter" saved at once, and the windows (ADD AND CHANGE IN A WINDOW): add or edit a currency, remove one,
// set its rate the way it is read ("1 USD = 1,310 IQD"), and close the business for good. Owner only (the database refuses
// others). Data only through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import { passwordChecks, passwordProblem } from "@fasolya/services/staff";
import type { BusinessSettings, City, CurrencyPage, CurrencySort, PaymentProvider, RateDirection, SettingsCurrency } from "@fasolya/services/settings";
import type { PcVersion, ShopPcStatus } from "@fasolya/services/shop-pc";
import { PAY_NAMES } from "@fasolya/services/settings";
import type { Sort } from "@fasolya/ui/components/Table";
import { useToast } from "@fasolya/ui/components/Toast";
import { latinDigits } from "@fasolya/ui/i18n";
import { useSession } from "../../session.tsx";
import { joinPage } from "@fasolya/ui/table-pages";
import { settingsHelp } from "./settings.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";
import { placeLink } from "../../customer-link.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "NOT_FOUND", "LOCATION_TOO_FAR", "BUSINESS_CLOSED", "WEAK_PASSWORD", "USERNAME_TAKEN", "CITY_REQUIRED",
  "STREET_REQUIRED", "NAME_REQUIRED", "PASSWORD_REQUIRED", "GPS_DENIED", "GPS_FAILED", "CURRENCY_LOCKED", "BASE_CURRENCY_DELETE", "CURRENCY_IN_USE", "CURRENCY_HAS_MONEY", "EMAIL_LOGIN_NEEDED", "LOGIN_AGAIN",
  "RATE_REQUIRED", "CODE_REQUIRED", "CONFIRM_REQUIRED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "EMERGENCY_CLOSED",
  "SERVER_NOT_PENDING", "SERVER_ELSEWHERE", "SWITCH_FINISHED", "SWITCH_BUSY", "CLOUD_ONLY", "OWNER_ONLY", "NO_UPDATE", "CLOUD_UNREACHABLE", "UPDATE_BAD_SIGNATURE", "UPDATE_BAD_PACKAGE", "UPDATE_POSTGRES_FAILED",
  "UPDATE_NOT_FOUND", "UPDATE_DISK_FULL", "UPDATE_NOT_SAVED",
  // the business's own payment account (ONLINE PAYMENT GATEWAY RULE)
  // (another account is saved at any time since 0370: each customer's payment keeps the account it is paid into)
  "GATEWAY_REFUSED", "GATEWAY_UNREACHABLE", "GATEWAY_LIVE_UNAVAILABLE", "TEST_PAYMENTS_OFF", "GATEWAY_NOT_TESTED", "SECRET_REQUIRED", "PAY_FIELDS_REQUIRED", "PAYMENTS_UNAVAILABLE"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

type Win = { kind: "currency"; currency: SettingsCurrency | null } | { kind: "remove"; currency: SettingsCurrency }
  | { kind: "rate"; currency: SettingsCurrency } | { kind: "close" } | { kind: "location" } | { kind: "pos" }
  | { kind: "approve_pc" } | { kind: "switch_pc" } | { kind: "move_pc" } | { kind: "back_pc" } | { kind: "disconnect_pc" } | { kind: "pos_reset" } | { kind: "update_pc" }
  | { kind: "payment" };
/** The three parts of Settings, a switch in the top bar (as designed in parked/apple-design/studio.html). */
/** The four tabs (owner, 2026-12-13): General (where the business is, the POS login, the link, the shop PC, closing it),
 *  Preferences (theme, language, notifications on this device), Currencies, Payments. The saved notes moved to the Menu page.
 *  (Replaced: Currencies, Business, Notes.) */
export type Part = "general" | "preferences" | "currencies" | "payments";

/** The three providers in the order the owner sees them (0299), their names (brand names, never translated), and the fields
 *  each one gives at its contract, with the shapes the database checks (fn_payment_gateway_settings_ok). */
export const PAY_PROVIDERS: PaymentProvider[] = ["zaincash", "fastpay", "qicard"];
export { PAY_NAMES };   // shared/services/settings.ts: Corrections names them too
export const PAY_FIELDS: Record<PaymentProvider, Record<string, RegExp>> = {
  zaincash: { client_id: /^[A-Za-z0-9._-]{8,100}$/ },
  fastpay: { store_id: /^[A-Za-z0-9._-]{3,64}$/ },
  // plain English letters, digits and signs (0315): Qi Card's header and login carry nothing else; Arabic digits are turned
  // into 0-9 as they are typed (setPayField)
  qicard: { terminal_id: /^[\x20-\x7e]{1,100}$/, username: /^[\x20-\x7e]{1,100}$/ },
};

export function useSettings(t: T) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(settingsHelp);
  const { db } = useServices();
  const { retry: readSession, session } = useSession();
  const toast = useToast();
  const [page, setPage] = useState<CurrencyPage | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [moreError, setMoreError] = useState<string | null>(null);
  const [loadingMore, setLoadingMore] = useState(false);
  const [sort, setSort] = useState<Sort>({ by: "code", descending: false });   // its arrow from the first load
  const asked = useRef(0);
  const [picked, setPicked] = useState<number | null>(null);
  const [saving, setSaving] = useState(false);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState({ code: "", symbol: "", isActive: true, rate: "", direction: "base_per_unit" as RateDirection, confirm: "" });
  // the General and Payments parts
  const [part, setPart] = useState<Part>("general");
  const [biz, setBiz] = useState<BusinessSettings | null>(null);
  const [bizError, setBizError] = useState<string | null>(null);
  const [loc, setLoc] = useState({ search: "", city: null as City | null, street: "", unit: "", directions: "", latitude: null as number | null,
    longitude: null as number | null, locating: false });
  const [cities, setCities] = useState<City[]>([]);
  const [pos, setPos] = useState({ username: "", password: "" });
  // the ZainCash window: test server or live, the client id, and a new secret (empty keeps the saved one)
  // the window's provider and what the owner types: the provider's fields (PAY_FIELDS) and its secret
  const [pay, setPay] = useState({ provider: "zaincash" as PaymentProvider, testMode: false, fields: {} as Record<string, string>, secret: "" });
  // the Shop PC card (SERVER APPROVAL RULE): its own load, so a refusal on the shop PC's address (CLOUD_ONLY) leaves the rest
  const [pc, setPc] = useState<ShopPcStatus | null>(null);
  const [pcError, setPcError] = useState<string | null>(null);
  // on the shop PC's own address: its version and the next one (the cloud's card is not there: CLOUD_ONLY)
  const [pcVer, setPcVer] = useState<PcVersion | null>(null);

  const ask = useCallback((offset: number) => withTimeout(db.settings.page({ sort: sort.by as CurrencySort, descending: sort.descending, offset })),
    [db, sort]);
  // the first 50, or (quiet, after a change) as many as the screen had
  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    // another filter, search or sort: its placeholders until its own rows come, never the old list (CLAUDE.md section 9)
    if (!quiet) { setLoadError(null); setMoreError(null); setPage(null); }
    try {
      let p = await ask(0);
      const want = quiet ? Math.max(page?.rows.length ?? 0, p.rows.length) : p.rows.length;
      while (p.rows.length < Math.min(want, p.total)) {
        const next = await ask(p.rows.length);
        if (next.rows.length === 0) break;
        p = joinPage(p.rows, next);
      }
      if (n === asked.current) { setPage(p); setLoadError(null); }
    } catch (e) { if (n === asked.current && !quiet) { setPage(null); setLoadError(errorKey(errorCode(e))); } }
  }, [ask, page?.rows.length]);
  // eslint-disable-next-line react-hooks/exhaustive-deps -- a new sort starts again from the top
  useEffect(() => { void load(); }, [ask]);
  const more = useCallback(async () => {
    if (!page || loadingMore || page.rows.length >= page.total) return;
    const n = asked.current;   // a filter, period or sort changed meanwhile: these 50 belong to the old list
    setLoadingMore(true); setMoreError(null);
    try { const next = await ask(page.rows.length); if (n === asked.current) setPage((p) => p && joinPage(p.rows, next)); }
    catch (e) { if (n === asked.current) setMoreError(errorKey(errorCode(e))); }
    finally { setLoadingMore(false); }
  }, [page, loadingMore, ask]);
  const list = useMemo(() => page?.rows ?? [], [page]);
  // shortcut: the base is found among the rows loaded; a business with more than 50 currencies could miss it, upgrade then
  const base = list.find((c) => c.isBase) ?? null;
  const current = list.find((c) => c.id === picked) ?? list[0] ?? null;

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w);
    const c = "currency" in w ? w.currency : null;
    setForm({ code: c?.code ?? "", symbol: c?.symbol ?? "", isActive: c?.isActive ?? true, confirm: "",
      rate: w.kind === "rate" && c?.rate ? String(c.rate) : "", direction: "base_per_unit" });
  }, []);
  const close = useCallback(() => setWin(null), []);

  // ── the General and Payments parts ──
  const loadPc = useCallback(async () => {
    setPcError(null);
    void withTimeout(db.shopPc.pcVersion()).then(setPcVer, () => setPcVer(null));
    try { setPc(await withTimeout(db.shopPc.status())); } catch (e) { setPc(null); setPcError(errorKey(errorCode(e))); }
  }, [db]);
  // the card follows the shop PC by itself (no reload): every 3 seconds while it switches or copies, every 30 while the
  // business works on it (its changes waiting, a warning when it falls silent); a failed refresh keeps what is shown
  const pcEvery = !pc ? 0 : pc.switchRequestedTo || pc.copy ? 3_000 : pc.syncType === "hybrid" && pc.hasServer ? 30_000 : 0;
  useEffect(() => {
    if (!pcEvery) return;
    const h = setInterval(() => { void withTimeout(db.shopPc.status()).then(setPc, () => undefined); }, pcEvery);
    return () => clearInterval(h);
  }, [pcEvery, db]);
  const loadBiz = useCallback(async () => {
    setBizError(null);
    void loadPc();
    try { setBiz(await withTimeout(db.settings.business())); } catch (e) { setBizError(errorKey(errorCode(e))); }
  }, [db, loadPc]);
  useEffect(() => { if ((part === "general" || part === "payments") && !biz) void loadBiz(); }, [part, biz, loadBiz]);
  // the cities matching what is typed (a pause first, so each letter is not a request)
  useEffect(() => {
    if (win?.kind !== "location" || loc.city) return;
    const id = setTimeout(() => { void withTimeout(db.settings.cities(loc.search)).then(setCities, () => setCities([])); }, 250);
    return () => clearTimeout(id);
  }, [db, win?.kind, loc.search, loc.city]);
  const openBiz = useCallback((kind: "location" | "pos" | "pos_reset" | "approve_pc" | "switch_pc" | "move_pc" | "back_pc" | "disconnect_pc" | "update_pc" | "payment", from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin({ kind });
    const l = biz?.location;
    if (kind === "location") { setLoc({ search: "", city: l?.city ?? null, street: l?.street ?? "", unit: l?.unit ?? "", directions: l?.directions ?? "",
      latitude: null, longitude: null, locating: false }); setCities([]); }
    if (kind === "pos" || kind === "pos_reset") setPos({ username: biz?.posUsername ?? "", password: "" });
  }, [biz]);
  // `ms`: how long to wait (a ZainCash check takes up to 25 seconds, the rest 10)
  const runBiz = useCallback(async (work: () => Promise<unknown>, message: string, ms?: number) => {
    setBusy(true); setProblem(null);
    try { await withTimeout(work(), ms); toast(message); setWin(null); await loadBiz(); }
    catch (e) { setProblem(errorCode(e)); }
    finally { setBusy(false); }
  }, [toast, loadBiz]);
  // "Use my current location": the device's own point, asked of the browser (the owner stands at the business)
  const locate = useCallback(() => {
    if (!("geolocation" in navigator)) return setProblem("GPS_FAILED");
    setLoc((l) => ({ ...l, locating: true })); setProblem(null);
    navigator.geolocation.getCurrentPosition(
      (p) => setLoc((l) => ({ ...l, latitude: Math.round(p.coords.latitude * 1e6) / 1e6, longitude: Math.round(p.coords.longitude * 1e6) / 1e6, locating: false })),
      (e) => { setLoc((l) => ({ ...l, locating: false })); setProblem(e.code === e.PERMISSION_DENIED ? "GPS_DENIED" : "GPS_FAILED"); },
      { enableHighAccuracy: true, timeout: 15000 });
  }, []);
  const saveLocation = useCallback(async () => {
    if (!loc.city) return setProblem("CITY_REQUIRED");
    if (!loc.street.trim()) return setProblem("STREET_REQUIRED");
    const c = loc.city;
    await runBiz(() => db.settings.setLocation({ idCity: c.id, street: loc.street, unit: loc.unit, directions: loc.directions,
      latitude: loc.latitude, longitude: loc.longitude }), t("toast.location"));
  }, [loc, runBiz, db, t]);
  const savePos = useCallback(async () => {
    if (!pos.username.trim()) return setProblem("NAME_REQUIRED");
    if (!biz?.posUsername && !pos.password) return setProblem("PASSWORD_REQUIRED");
    if (pos.password && passwordProblem(pos.password)) return setProblem("WEAK_PASSWORD");
    await runBiz(() => db.settings.setPosLogin(pos.username, pos.password || null), t("toast.pos"));
    setPos((p) => ({ ...p, password: "" }));
  }, [pos, biz, runBiz, db, t]);
  // a hybrid business on its cloud address: only a new password, which the shop PC takes (OWNER PASSWORD FROM THE CLOUD RULE)
  const savePosReset = useCallback(async () => {
    if (!pos.password) return setProblem("PASSWORD_REQUIRED");
    if (passwordProblem(pos.password)) return setProblem("WEAK_PASSWORD");
    await runBiz(() => db.settings.resetPosPassword(pos.password), t("toast.pos_reset"));
    setPos((p) => ({ ...p, password: "" }));
    void loadPc();
  }, [pos, runBiz, db, t, loadPc]);
  // ONLINE PAYMENT GATEWAY RULE: the logins go to the payment-gateway cloud function, which saves them only if ZainCash accepts
  // them; the secret is typed again only to change it (the saved one is never shown, only its last 4 characters)
  const savedPay = (provider: PaymentProvider) => biz?.payments?.find((g) => g.provider === provider) ?? null;
  /** The window on one provider (its card's Set up or Change; owner, 2026-12-13: no provider switch inside it): its saved
   *  fields (never the secret), or empty ones. */
  const pickPay = (provider: PaymentProvider) => {
    const g = biz?.payments?.find((x) => x.provider === provider);
    // test payments only where the cloud takes them (the development project): elsewhere always live, with no choice shown
    setPay({ provider, testMode: !!biz?.testPayments && (g?.testMode ?? true), secret: "",
      fields: Object.fromEntries(Object.keys(PAY_FIELDS[provider]).map((k) => [k, g?.settings[k] ?? ""])) });
    setProblem(null);
  };
  const savePayment = useCallback(async () => {
    const want = PAY_FIELDS[pay.provider];
    if (Object.entries(want).some(([k, re]) => !re.test((pay.fields[k] ?? "").trim()))) return setProblem("PAY_FIELDS_REQUIRED");
    if (!biz?.payments?.some((g) => g.provider === pay.provider) && !pay.secret.trim()) return setProblem("SECRET_REQUIRED");
    const name = PAY_NAMES[pay.provider];
    await runBiz(() => db.settings.savePaymentGateway({ provider: pay.provider, testMode: pay.testMode, settings: pay.fields, secret: pay.secret.trim() || null }),
      t("toast.pay_saved", { name }), 30_000);
    setPay((p) => ({ ...p, secret: "" }));
  }, [pay, biz, runBiz, db, t]);
  // "Test connection": ZainCash is asked again with the saved logins; a refusal switches online payment off (the card shows it)
  const [testing, setTesting] = useState<PaymentProvider | null>(null);
  const testPayment = useCallback(async (provider: PaymentProvider) => {
    if (testing) return;
    setTesting(provider);
    try { const r = await db.settings.testPaymentGateway(provider); toast(t(r.passed ? "toast.pay_test_ok" : "toast.pay_test_failed", { name: PAY_NAMES[provider] })); }
    catch (e) { toast(t(errorKey(errorCode(e)))); }
    finally { await loadBiz(); setTesting(null); }
  }, [testing, db, toast, t, loadBiz]);
  // "Customers can pay online": one tap saves it; the switch shows what the cloud then holds (read again)
  const [paySwitching, setPaySwitching] = useState<PaymentProvider | null>(null);
  const setPayOn = useCallback(async (provider: PaymentProvider, on: boolean) => {
    if (paySwitching) return;
    setPaySwitching(provider);
    try { await withTimeout(db.settings.setPaymentGatewayEnabled(provider, on)); toast(t(on ? "toast.pay_on" : "toast.pay_off", { name: PAY_NAMES[provider] })); }
    catch (e) { toast(t(errorKey(errorCode(e)))); }
    finally { await loadBiz(); setPaySwitching(null); }
  }, [paySwitching, db, toast, t, loadBiz]);
  // the Shop PC: approve exactly the PC shown (another may have asked since: SERVER_NOT_PENDING, and the card is read again),
  // say no to it, or switch the business to the approved one
  const approvePc = useCallback(async () => {
    const id = pc?.pending?.id;
    if (!id) return;
    await runBiz(() => db.shopPc.approve(id), t("toast.pc_approved"));
    void loadPc();
  }, [pc, runBiz, db, t, loadPc]);
  const rejectPc = useCallback(async () => {
    if (busy) return;
    setBusy(true);
    try { await withTimeout(db.shopPc.reject()); toast(t("toast.pc_rejected")); }
    catch (e) { toast(t(errorKey(errorCode(e)))); }
    finally { setBusy(false); void loadPc(); }
  }, [busy, db, toast, t, loadPc]);
  const switchPc = useCallback(async () => {
    await runBiz(() => db.shopPc.switchToShopPc(), t("toast.pc_switch"));
    void loadPc();
  }, [runBiz, db, t, loadPc]);
  // disconnecting the shop PC in cloud mode: removes it from the business and cuts off its cloud logins immediately
  const disconnectPc = useCallback(async () => {
    await runBiz(() => db.shopPc.disconnect(), t("toast.pc_disconnected"));
    void loadPc();
  }, [runBiz, db, t, loadPc]);
  // back to the cloud (SYNC BARRIER): the shop PC sends what waits, then the cloud takes over
  const movePc = useCallback(async () => {
    await runBiz(() => db.shopPc.moveToCloud(), t("toast.pc_move"));
    void loadPc();
  }, [runBiz, db, t, loadPc]);
  // the move back to the cloud taken back before the shop PC finished it: the business stays on its shop PC (no window: asking
  // again undoes it, as saying no to a waiting PC)
  const cancelMove = useCallback(async () => {
    if (busy) return;
    setBusy(true);
    try { await withTimeout(db.shopPc.cancelMove()); toast(t("toast.pc_cancel_move")); }
    catch (e) { toast(t(errorKey(errorCode(e)))); }
    finally { setBusy(false); void loadPc(); }
  }, [busy, db, toast, t, loadPc]);
  // GO BACK TO CLOUD: the switch is stopped; who is signed in is read again, so this screen is not view only any more
  const backPc = useCallback(async () => {
    await runBiz(() => db.shopPc.goBackToCloud(), t("toast.pc_back"));
    void loadPc(); void readSession();
  }, [runBiz, db, t, loadPc, readSession]);
  // Update now (the owner, on the shop PC): the PC finishes its printing and starts the new version; this screen loses the
  // PC for a few seconds ("server offline") and comes back by itself
  const updatePc = useCallback(async () => {
    await runBiz(() => db.shopPc.updateNow(), t("toast.pc_update"));
  }, [runBiz, db, t]);
  const run = useCallback(async (work: () => Promise<unknown>, message: string) => {
    setBusy(true); setProblem(null);
    try { await withTimeout(work()); toast(message); setWin(null); await load(true); }
    catch (e) { setProblem(errorCode(e)); }
    finally { setBusy(false); }
  }, [toast, load]);

  const saveCurrency = useCallback(async () => {
    if (win?.kind === "remove") { const c = win.currency; setPicked(null); return run(() => db.settings.deleteCurrency(c), t("toast.deleted", { code: c.code })); }
    if (win?.kind !== "currency") return;
    const code = form.code.trim().toUpperCase();
    if (!/^[A-Z]{3}$/.test(code) || !form.symbol.trim()) return setProblem("CODE_REQUIRED");
    const c = win.currency;
    if (c) return run(() => db.settings.updateCurrency(c, { code, symbol: form.symbol, isActive: form.isActive }), t("toast.saved", { code }));
    return run(() => db.settings.addCurrency(code, form.symbol), t("toast.added", { code }));
  }, [win, form, run, db, t]);
  const saveRate = useCallback(async () => {
    if (win?.kind !== "rate") return;
    const n = Number(form.rate.trim().replace(/[٠-٩]/g, (d) => String(d.charCodeAt(0) - 0x0660)).replace("٫", ".").replace(/,/g, ""));
    if (!form.rate.trim() || !Number.isFinite(n) || n <= 0) return setProblem("RATE_REQUIRED");
    const c = win.currency;
    await run(() => db.settings.setRate(c.id, n, form.direction), t("toast.rate", { code: c.code }));
  }, [win, form, run, db, t]);
  // "Taken at the counter" is saved the moment it is turned; a refusal says why and the switch stays as the database has it
  const setOffered = useCallback(async (c: SettingsCurrency, on: boolean) => {
    if (saving) return;
    setSaving(true);
    try { await withTimeout(db.settings.updateCurrency(c, { code: c.code, symbol: c.symbol, isActive: on })); toast(t(on ? "toast.on" : "toast.off", { code: c.code })); }
    catch (e) { toast(t(errorKey(errorCode(e)))); }
    finally { await load(true); setSaving(false); }
  }, [saving, db, toast, t, load]);
  // "Show in search engines" (SEARCH LISTING RULE): one tap saves it; the switch is still while it saves, and shows what
  // the cloud now holds (read again), so a refused tap never leaves it looking on
  const [listing, setListing] = useState(false);
  const setInSearch = useCallback(async (on: boolean) => {
    if (listing) return;
    setListing(true);
    try { await withTimeout(db.settings.setSearchListing(on)); toast(t(on ? "toast.search_on" : "toast.search_off")); }
    catch (e) { toast(t(errorKey(errorCode(e)))); }
    finally { await loadBiz(); setListing(false); }
  }, [listing, db, toast, t, loadBiz]);
  /** The word typed: until then "Close it for good" is faded (owner, 2026-12-07: lit before typing, it looked like one tap closes). */
  const closeReady = form.confirm.trim().toUpperCase() === t("close.word").toUpperCase();
  const closeBusiness = useCallback(async () => {
    if (!closeReady) return setProblem("CONFIRM_REQUIRED");
    await run(() => db.settings.closeBusiness(), t("toast.closed"));
  }, [closeReady, run, db, t]);

  // the business's addresses, from its link name (owner, 2026-12-06: nothing showed it once signed in)
  const slug = session?.business.slug ?? null;
  const copyLink = async () => {
    if (!slug) return;
    try { await navigator.clipboard.writeText(placeLink(slug)); toast(t("toast.copied")); }
    catch { toast(t("toast.copy_failed")); }   // a plain http page (emergency mode) has no clipboard: the link stays on screen
  };
  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => {
    void load(true);
    if (biz) { void withTimeout(db.settings.business()).then(setBiz, () => undefined); void withTimeout(db.shopPc.status()).then(setPc, () => undefined); }
  });
  return {
    slug, copyLink, isOwner: !!session?.isOwner,
    loading: page === null && loadError === null, loadError, retry: () => void load(), list, base, current, picked, pick: setPicked,
    sort, setSort, paging: { loaded: list.length, total: page?.total ?? 0, loadingMore, onMore: () => void more(), failed: moreError ? t(moreError) : null },
    saving, setOffered,
    win, origin, open, close, busy, problem,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    saveCurrency, saveRate, closeBusiness, closeReady,
    part, setPart, biz, bizError, retryBiz: () => void loadBiz(), openBiz, listing, setInSearch,
    loc, setLoc: <K extends keyof typeof loc>(k: K, v: (typeof loc)[K]) => { setLoc((l) => ({ ...l, [k]: v })); setProblem(null); }, cities, locate, saveLocation,
    pos, posChecks: passwordChecks(pos.password), setPos: <K extends keyof typeof pos>(k: K, v: (typeof pos)[K]) => { setPos((p) => ({ ...p, [k]: v })); setProblem(null); }, savePos, savePosReset,
    pc, pcError, approvePc, rejectPc, switchPc, disconnectPc, movePc, cancelMove, backPc, pcVer, updatePc,
    savedPay, pay, setPay: <K extends keyof typeof pay>(k: K, v: (typeof pay)[K]) => { setPay((p) => ({ ...p, [k]: v })); setProblem(null); },
    setPayField: (k: string, v: string) => { setPay((p) => ({ ...p, fields: { ...p.fields, [k]: latinDigits(v) } })); setProblem(null); },
    openPay: (provider: PaymentProvider, from: DOMRect | null) => { openBiz("payment", from); pickPay(provider); },
    savePayment, testPayment, testing, setPayOn, paySwitching,
  };
}
export type SettingsState = ReturnType<typeof useSettings>;
