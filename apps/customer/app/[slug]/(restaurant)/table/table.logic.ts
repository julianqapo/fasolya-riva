// apps/customer/app/[slug]/(restaurant)/table/table.logic.ts — the table page (go.fasolya.com/<slug>/table), where the
// seated customer orders, sees the bill, gifts and chats, in four tabs (owner, 2026-11-27):
//   Menu: the place's menu ordering to this table (useOrder, at my table).
//   Bill (and the top of Menu): the orders waiting for the place or refused by it, the bill (get_my_bill) for the whole table or
//   only what I ordered (0292), Ask for the bill (ask_for_bill), Pay online with the place's ZainCash (0296: Pay full, Pay mine or a
//   custom amount; the payment-gateway cloud function sends the customer to ZainCash's page and confirms it on the way back),
//   Leave table.
//   Gifts: this month's gift (one received per restaurant a month: GIFT WISH RULE), the customer's own wish (make,
//   cancel), the wishes of others here (gift one: it goes on this table's bill).
//   Chat: "Open to chat" (set_enable_chat, the same switch as Account's: off = nobody here sees or asks them), the people
//   here (list_people_here) and each one's state (list_my_chats), asking to chat, answering, the chat itself (messages
//   live, 50 at a time: the newest first, the 50 before each time the customer scrolls to the top), Block.
// The open tab and chat are the page's address (table.address.ts); messages and half-written ones are kept per chat.
// Changes at this place arrive live (chats) and every 20 seconds (bill, wishes). Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { usePathname, useRouter, useSearchParams } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { DbError, errorCode, NO_ANSWER } from "@fasolya/services/errors";
import { joinChatPage, type Chat, type ChatPages, type MyBill, type MyOrders, type PayChoice, type PayMethod, type Person, type Seat,
  type Wish } from "@fasolya/services/customer";
import { newRequestKey } from "@fasolya/services/request-key";
import { useLanguage } from "@fasolya/ui/language";
import { checkAmount } from "@fasolya/ui/i18n";
import { billShown } from "./table.bill.ts";
import { useToast } from "@fasolya/ui/components/Toast";
import { useOrder } from "../../../order.logic.ts";
import { useWhenOnline } from "../../../online.ts";
import { useOnReturn } from "../../../on-return.ts";
import { useShownAgain } from "../../../shown-again.ts";
import { useSession } from "../../../session.tsx";
import { addressOf, putBack, readAddress, type Tab } from "./table.address.ts";

const KNOWN = ["OFFLINE", "TIMEOUT", "LOGIN_AGAIN", "CHAT_KEY_MISSING", "CHAT_NOT_ENCRYPTED", "NOT_SEATED", "BILL_CLOSED", "NICKNAME_REQUIRED", "PRODUCT_UNAVAILABLE", "COST_MISSING", "WISH_EXISTS", "WISH_MONTH_USED",
  "PRICE_MISSING", "WISH_TAKEN", "WISH_ALREADY_GIFTED", "ORDER_NOT_PENDING", "CHAT_EXISTS", "CHAT_UNAVAILABLE", "CHAT_OFF", "NOT_FOUND", "INVALID_VALUE",
  "NO_PERMISSION", "CUSTOMER_INACTIVE", "BUSINESS_CLOSED", "SUBSCRIPTION_EXPIRED",
  // Pay online (ONLINE PAYMENT GATEWAY RULE)
  "PAYMENTS_OFF", "PAYMENTS_PAUSED", "GATEWAY_CURRENCY", "NOTHING_TO_PAY", "PAYMENT_WAITING", "OVERPAY", "NEGATIVE_VALUE", "AMOUNT_DECIMALS", "NUMBER_TOO_BIG", "GATEWAY_UNREACHABLE",
  "PAYMENTS_UNAVAILABLE", "AMOUNT_REQUIRED", "PAYMENT_STARTED", "PAYMENT_TRY_FAILED", "REQUEST_KEY_REUSED"];
/** After these (and REQUEST_KEY_REUSED: the key was used for something else) the tap's try is over or already with the
 *  provider: the next tap is a new try. Why GATEWAY_UNREACHABLE too: the cloud function marked that try failed, so the same key only gave it back, and
 *  the customer read "Someone at your table is paying" with nobody else there. PAYMENTS_UNAVAILABLE keeps the key: a try cut
 *  off halfway is started again by the same tap. */
const NEW_TAP = ["PAYMENT_WAITING", "PAYMENT_STARTED", "PAYMENT_TRY_FAILED", "GATEWAY_UNREACHABLE"];
export const tableErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
export type Win = null | "leave" | "wish" | "invite" | "pay" | { gift: Wish };

export function useTable(slug: string, t: (k: string, v?: Record<string, string | number>) => string) {
  const { place: placeSvc, table, orders, account } = useCustomerServices();
  const { session, setProfile } = useSession();
  const me = session?.profile ?? null;
  const o = useOrder(slug, { atTable: true });
  const router = useRouter();
  const params = useSearchParams();
  const toast = useToast();
  const path = usePathname();
  const { tab, chat: chatId } = readAddress(params);
  /** Opens a tab, or a chat on its tab. Not once the customer left this page: an answer that comes late never moves them. */
  const go = useCallback((to: Tab, chat: number | null = null) => {
    if (window.location.pathname === path) window.history.replaceState(null, "", addressOf(to, chat));
  }, [path]);
  const [seat, setSeat] = useState<Seat | null | undefined>(undefined);
  const [bill, setBill] = useState<MyBill | null>(null);
  const [onlyMine, setOnlyMine] = useState(false);   // the Bill tab's filter: the whole table, or only what I ordered (0292)
  const [mine, setMine] = useState<MyOrders | null>(null);
  const [wishes, setWishes] = useState<Wish[]>([]);
  const [people, setPeople] = useState<Person[]>([]);
  const [chats, setChats] = useState<Chat[]>([]);
  // per chat, so what was written to Lana never shows, or goes, to Sara; a chat not read yet has no entry. `held` is the same,
  // for the reads: each one starts from what the read before it left (joinChatPage)
  const [messages, setMessages] = useState<Record<number, ChatPages>>({});
  const held = useRef<Record<number, ChatPages>>({});
  // each chat's reads, one after another (a live change, a sent message and scrolling up can ask at once); and the chats whose
  // older page is asked for now, so scrolling further up asks once
  const reads = useRef(new Map<number, Promise<unknown>>());
  const olderAsked = useRef(new Set<number>());
  const [codes, setCodes] = useState<Record<number, string[] | null>>({});   // each chat's six pictures (CHAT ENCRYPTION RULE)
  const [drafts, setDrafts] = useState<Record<number, string>>({});
  const [chatError, setChatError] = useState<{ chat: number; key: string } | null>(null);
  const [win, setWin] = useState<Win>(null);
  const [wishPick, setWishPick] = useState<number | null>(null);
  const [orderOpen, setOrderOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // a window's own refusal (leave, wish, gift): kept apart from `error`, which every successful reload clears, so the
  // reason stays in the window until it is closed (CLEAR ERRORS). Example: Make a wish without a nickname said nothing.
  const [winError, setWinError] = useState<string | null>(null);
  const sending = useRef(false);
  // Pay online: the choice, the amount typed for "custom", and the tap's key (a "Try again" sends the same one: REQUEST KEY RULE)
  const [pay, setPay] = useState({ choice: "mine" as PayChoice, amount: "", method: "zaincash" as PayMethod });
  const payKey = useRef<string | null>(null);
  const { language } = useLanguage();

  const id = o.place?.id ?? null;
  const here = !!seat && id !== null && seat.idBusiness === id;
  const asked = useRef(0);

  const load = useCallback(async () => {
    const n = ++asked.current;
    try {
      const s = await placeSvc.seat();
      if (n !== asked.current) return;
      setSeat(s);
      if (!s || id === null || s.idBusiness !== id) { setError(null); return; }
      const [b, m, w, p, c] = await Promise.all([table.bill(id), orders.mine(), table.wishes(id), table.people(id), table.chats(id)]);
      if (n !== asked.current) return;
      setBill(b); setMine(m); setWishes(w); setPeople(p); setChats(c); setError(null);
    } catch (e) { if (n === asked.current) setError(tableErrorKey(errorCode(e))); }
  }, [placeSvc, table, orders, id]);
  useEffect(() => { void load(); const h = setInterval(() => void load(), 20_000); return () => clearInterval(h); }, [load]);
  useWhenOnline(!!error, load);

  /** Reads one page of a chat once its read before is done, so the page starts where what the phone holds ends: "newer" (what
   *  came after the last message held; the newest 50 when nothing is held yet) or "older" (the 50 before the first). */
  const readPage = useCallback((c: number, asked: "newer" | "older") => {
    const next = (reads.current.get(c) ?? Promise.resolve()).then(async () => {
      const had = held.current[c], first = had?.messages[0]?.id, last = had?.messages.at(-1)?.id;
      if (id === null || (asked === "older" && (!had?.older || first === undefined))) return;
      const kind = asked === "older" ? "older" : last === undefined ? "newest" : "newer";
      const v = await table.messages(id, c, kind === "older" ? { before: first } : kind === "newer" ? { after: last } : {});
      held.current = { ...held.current, [c]: joinChatPage(had, v, kind) };
      setMessages(held.current); setCodes((all) => ({ ...all, [c]: v.code })); setChatError(null);
    });
    reads.current.set(c, next.catch(() => undefined));   // a failed read never stops the next one
    return next;
  }, [table, id]);
  const loadMessages = useCallback(async () => {
    if (!chatId || id === null) return;
    try { await readPage(chatId, "newer"); }
    catch (e) { setChatError({ chat: chatId, key: tableErrorKey(errorCode(e)) }); }   // shown only while nothing was read yet
  }, [readPage, chatId, id]);
  const loadMessagesRef = useRef(loadMessages);
  loadMessagesRef.current = loadMessages;
  /** Scrolled to the top: the 50 messages before the first one shown. A failure says why; the next scroll up asks again. */
  const showOlder = useCallback(() => {
    if (!chatId || olderAsked.current.has(chatId) || !held.current[chatId]?.older) return;
    const c = chatId;
    olderAsked.current.add(c);
    void readPage(c, "older").catch((e) => toast(t(tableErrorKey(errorCode(e))), "danger")).finally(() => olderAsked.current.delete(c));
  }, [chatId, readPage, toast, t]);
  useEffect(() => { void loadMessages(); }, [loadMessages]);
  useEffect(() => {   // a chat just accepted in the bell is not in the list read before it: without this it opened up to 20 seconds later
    if (chatId && id !== null) void table.chats(id).then(setChats, () => {});
  }, [chatId, id, table]);
  useEffect(() => {   // live: a message or a chat change at this place; loadMessages held in a ref so switching chats does not churn the channel
    if (!here || id === null) return;
    return table.watch(id, () => { void loadMessagesRef.current(); void table.chats(id).then(setChats, () => {}); void table.people(id).then(setPeople, () => {}); });
  }, [here, id, table]);
  useOnReturn(() => { void load(); void loadMessagesRef.current(); });

  /** One request at a time; the message shows in a toast, or in the open window. */
  const run = useCallback(async (work: () => Promise<void>, done?: string, inWindow = false) => {
    if (sending.current) return false;
    sending.current = true; setBusy(true);
    try { await work(); if (done) toast(t(done)); await load(); return true; }
    catch (e) { const k = tableErrorKey(e instanceof DbError ? e.code : errorCode(e)); if (inWindow) setWinError(k); else toast(t(k), "danger"); await load(); return false; }
    finally { sending.current = false; setBusy(false); }
  }, [toast, t, load]);

  // this place's waiting orders (Bill) and this table's gift wish (Gifts), from the customer's own orders
  // and the ones the place refused or never answered since the customer sat down, so an order never just vanishes
  // (owner, 2026-11-29: "they don't know what happened"); an approved one is on the bill, a cancelled one was their own tap
  const waiting = useMemo(() => (mine?.waiting ?? []).filter((w) => w.idBusiness === id && !w.isGiftWish && w.type === "on_site"
    && (w.status === "pending" || ((w.status === "rejected" || w.status === "expired") && !!seat && w.createdAt >= seat.since))), [mine, id, seat]);
  const myWish = useMemo(() => (mine?.waiting ?? []).find((w) => w.idBusiness === id && w.isGiftWish && w.status === "pending") ?? null, [mine, id]);
  const giftThisMonth = useMemo(() => {
    const now = new Date();
    return (mine?.waiting ?? []).find((w) => w.idBusiness === id && w.isGiftWish && w.status === "approved"
      && new Date(w.createdAt).getMonth() === now.getMonth() && new Date(w.createdAt).getFullYear() === now.getFullYear()) ?? null;
  }, [mine, id]);
  // the bill's join link, for the QR a friend scans to join this table (JOIN CODE RULE: sharing it is how guests invite)
  const inviteLink = bill && typeof window !== "undefined" ? `${window.location.origin}/${slug}/join/${bill.idReservation}/${bill.joinToken}` : null;
  const chatOf = (idJoin: number) => chats.find((c) => c.idJoin === idJoin) ?? null;
  const chat = chats.find((c) => c.id === chatId) ?? null;
  const draft = chat ? drafts[chat.id] ?? "" : "";
  const write = (c: number, text: string | ((was: string | undefined) => string)) =>
    setDrafts((all) => ({ ...all, [c]: typeof text === "string" ? text : text(all[c]) }));
  useEffect(() => { setOrderOpen(false); }, [tab]);   // another tab: the phone's order screen is closed

  // ── Pay online (0296) ── what each choice charges, from the database (get_my_bill's pay_amounts, 0339), so the window
  // shows the others' pending payments and exactly what Pay charges. Before 0339: worked out here, without them.
  const left = bill ? Math.max(0, Math.floor(bill.total - bill.paid)) : 0;
  const paidMine = (bill?.online ?? []).filter((p) => p.status === "paid" || p.status === "pending").reduce((a, p) => a + p.amount, 0);
  const payAmounts = bill?.payAmounts ? { full: bill.payAmounts.left, mine: bill.payAmounts.mine, pending: bill.payAmounts.pending }
    : { full: left, mine: Math.max(0, Math.min(left, Math.floor((bill?.myTotal ?? 0) - paidMine))), pending: 0 };
  /** Pay: the payment-gateway cloud function starts the payment with the way chosen, then the customer goes to its page. */
  const startPay = useCallback(async () => {
    if (id === null || sending.current) return;
    let typed: number | null = null;
    if (pay.choice === "custom") {
      const r = checkAmount(pay.amount);   // the shared reader: any language's digits, with specific error codes
      if (!r.ok) { setWinError(tableErrorKey(r.code === "EMPTY" || r.code === "INVALID" ? "AMOUNT_REQUIRED" : r.code)); return; }
      if (r.value <= 0) { setWinError(tableErrorKey("NEGATIVE_VALUE")); return; }
      typed = r.value;
    }
    payKey.current ??= newRequestKey();
    sending.current = true; setBusy(true); setWinError(null);
    try {
      const method = bill?.payMethods.includes(pay.method) ? pay.method : bill?.payMethods[0] ?? "zaincash";
      const r = await table.payOnline(id, pay.choice, typed, payKey.current, language, method);
      payKey.current = null;
      window.location.assign(r.redirectUrl);   // the provider's own page; it sends the customer back to ?paid=<try>
    } catch (e) {
      const code = e instanceof DbError ? e.code : errorCode(e);
      if (code === "REQUEST_KEY_REUSED" || NEW_TAP.includes(code)) payKey.current = null;
      void load();   // the bill read again: a payment that started or ended meanwhile shows in the window's numbers (0339)
      setWinError(tableErrorKey(code)); sending.current = false; setBusy(false);
    }
  }, [id, bill, pay, table, language, load]);
  // Back from the provider's page without paying: the phone shows this page as it was left, still busy from the tap that
  // left it (shown-again.ts). It works again, and the bill is read again: the payment just started shows as pending (0339)
  useShownAgain(useCallback(() => { sending.current = false; setBusy(false); void load(); }, [load]));
  // back from the provider's page (?paid=<try>): asked once, never trusting the way back; clean the address only once
  // confirmation settles (keep ?paid= on offline/timeout/gateway unreachable so a reload retries it)
  const paidId = Number(params.get("paid") ?? NaN);
  const confirmed = useRef<number | null>(null);
  useEffect(() => {
    if (id === null || !Number.isSafeInteger(paidId) || paidId <= 0 || confirmed.current === paidId) return;
    confirmed.current = paidId;
    const clearPaid = () => {
      const u = new URL(window.location.href);
      u.searchParams.delete("paid");
      window.history.replaceState(null, "", u.pathname + u.search);
    };
    void table.confirmOnline(id, paidId).then((r) => {
      clearPaid();
      toast(
        t(r.status === "paid" ? (r.overpaid ? "pay.overpaid" : "pay.done") : r.status === "failed" ? "pay.failed" : "pay.waiting"),
        r.status === "failed" || (r.status === "paid" && r.overpaid) ? "danger" : undefined,
      );
      void load();
    }, (e) => {
      // the provider did not answer the check: the payment may well be done, and the sweep records it within minutes (0302)
      const code = errorCode(e);
      if (!NO_ANSWER.includes(code) && code !== "GATEWAY_UNREACHABLE") clearPaid();
      toast(t(code === "GATEWAY_UNREACHABLE" ? "pay.waiting" : tableErrorKey(code)), code === "GATEWAY_UNREACHABLE" ? undefined : "danger");
    });
  }, [id, paidId, table, toast, t, load]);

  return {
    o, seat, here, tab, setTab: (x: Tab) => go(x, x === tab ? chatId : null),
    // giftReady: my orders are loaded, so the gift card can tell unused, wished, gifted and used apart (before, it said
    // "unused" with Make a wish for a moment while loading)
    giftReady: mine !== null, bill, inviteLink,
    /** "Only mine" on the Bill tab, and what it lists: the whole table, or the dishes ordered from this phone (billShown). */
    onlyMine, setOnlyMine, billShown: bill ? billShown(bill, onlyMine) : null, waiting, wishes, myWish, giftThisMonth, people, chats, chatOf, chat, draft, setDraft: (text: string) => { if (chat) write(chat.id, text); },
    /** The open chat's messages held so far, oldest to newest; undefined until they are read (chatError: why they could not be).
     *  older: messages come before the first one (showOlder reads the 50 before it). */
    messages: chat ? messages[chat.id]?.messages : undefined, older: chat ? messages[chat.id]?.older ?? false : false, showOlder, code: chat ? codes[chat.id] ?? null : null, chatError: chat && chatError?.chat === chat.id ? chatError.key : null, retryChat: loadMessages,
    win, wishPick, setWishPick, error, winError, busy, orderOpen,
    retry: () => { if (o.loadError) void o.retry(); void load(); }, back: () => router.push("/"),
    openOrder: () => setOrderOpen(true), closeOrder: () => setOrderOpen(false),
    openChat: (c: Chat) => go("chat", c.id), closeChat: () => go("chat"),
    // the pay window starts on Pay mine, or on Pay full when nothing was ordered from this phone
    openWin: (w: Win) => { setWinError(null); setWishPick(null); if (w === "pay") setPay((x) => ({ ...x, choice: payAmounts.mine > 0 ? "mine" : "full", amount: "" })); setWin(w); },
    payMethods: bill?.payMethods ?? [], payMethod: bill?.payMethods.includes(pay.method) ? pay.method : bill?.payMethods[0] ?? null,
    pay, setPay: (p: Partial<typeof pay>) => { setPay((x) => ({ ...x, ...p })); setWinError(null); }, payAmounts, startPay,
    closeWin: () => { if (!sending.current) { setWin(null); setWinError(null); } },
    copyInvite: async () => {
      if (!inviteLink) return;
      try { await navigator.clipboard.writeText(inviteLink); toast(t("link_copied")); } catch { toast(t("copy_failed"), "danger"); }
    },
    placeOrder: async () => {
      const sent = await o.send();   // "already": an earlier try went through (its reply was lost); it shows under your orders here
      if (sent) { setOrderOpen(false); toast(t(sent === "already" ? "order_already_sent" : "order_sent_table", { name: o.place?.name ?? "" })); void load(); }
    },
    askForBill: () => id !== null && run(() => table.askForBill(id), "bill_asked"),
    leave: () => id !== null && run(async () => { await table.leave(id); setWin(null); router.replace(`/${slug}`); }, "left", true),
    cancelOrder: (group: string) => id !== null && run(() => orders.cancel(id, group), "order_cancelled"),
    makeWish: () => id !== null && wishPick !== null && run(async () => { await table.makeWish(id, wishPick); setWin(null); }, "wished", true),
    cancelWish: () => id !== null && myWish && run(() => orders.cancel(id, myWish.group), "wish_cancelled"),
    gift: (w: Wish) => id !== null && run(async () => { await table.gift(id, w.id); setWin(null); }, "gift_sent", true),
    // the customer's own chat switch; null until their account is read (no switch is drawn then). Off also declines the
    // requests waiting for them, so the reload after it (run) shows those rows as declined at once.
    chatOn: me ? me.enableChat : null,
    setChat: (on: boolean) => me && run(async () => { await account.setChat(on); setProfile({ ...me, enableChat: on }); },
      on ? "chat_turned_on" : "chat_turned_off"),
    ask: (p: Person) => id !== null && run(() => table.askToChat(id, p.idJoin), "request_sent"),
    answer: (c: Chat, yes: boolean) => id !== null && run(async () => { await table.answerChat(id, c.id, yes); if (yes) go("chat", c.id); }, yes ? undefined : "declined"),
    block: (c: Chat) => id !== null && run(async () => { await table.block(id, null, c.id); go("chat"); }, "blocked"),
    send: async () => {
      const body = draft.trim();
      if (!body || !chat || id === null || sending.current) return;
      const c = chat.id;
      write(c, "");   // gone from the box on the tap, so a word typed while it is sent is never wiped; a failure puts it back
      await run(async () => {
        try { await table.send(id, c, body); } catch (e) { write(c, (typed) => putBack(body, typed)); throw e; }
        await loadMessages();
      });
    },
  };
}
export type TableState = ReturnType<typeof useTable>;
