// apps/customer/app/[slug]/(restaurant)/table/table.logic.ts — the table page (go.fasolya.com/<slug>/table), where the
// seated customer orders, sees the bill, gifts and chats, in four tabs (owner, 2026-11-27):
//   Menu: the place's menu ordering to this table (useOrder, at my table).
//   Bill (and the top of Menu): the orders waiting for the place or refused by it, the bill (get_my_bill), Ask for the bill (ask_for_bill), Leave table.
//   Gifts: this month's gift (one received per restaurant a month: GIFT WISH RULE), the customer's own wish (make,
//   cancel), the wishes of others here (gift one: it goes on this table's bill).
//   Chat: "Open to chat" (set_enable_chat, the same switch as Account's: off = nobody here sees or asks them), the people
//   here (list_people_here) and each one's state (list_my_chats), asking to chat, answering, the chat itself (messages
//   live), Block.
// Changes at this place arrive live (chats) and every 20 seconds (bill, wishes). Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useRouter, useSearchParams } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { DbError, errorCode } from "@fasolya/services/errors";
import type { Chat, Message, MyBill, MyOrders, Person, Seat, Wish } from "@fasolya/services/customer";
import { useToast } from "@fasolya/ui/components/Toast";
import { useOrder } from "../../../order.logic.ts";
import { useSession } from "../../../session.tsx";

const KNOWN = ["OFFLINE", "TIMEOUT", "NOT_SEATED", "BILL_CLOSED", "NICKNAME_REQUIRED", "PRODUCT_UNAVAILABLE", "WISH_EXISTS", "WISH_MONTH_USED",
  "PRICE_MISSING", "WISH_TAKEN", "WISH_ALREADY_GIFTED", "ORDER_NOT_PENDING", "CHAT_EXISTS", "CHAT_UNAVAILABLE", "CHAT_OFF", "NOT_FOUND", "INVALID_VALUE",
  "NO_PERMISSION", "CUSTOMER_INACTIVE", "BUSINESS_CLOSED"];
export const tableErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
export const TABS = ["menu", "bill", "gifts", "chat"] as const;
export type Tab = (typeof TABS)[number];
export type Win = null | "leave" | "wish" | "invite" | { gift: Wish };

export function useTable(slug: string, t: (k: string, v?: Record<string, string | number>) => string) {
  const { place: placeSvc, table, orders, account } = useCustomerServices();
  const { session, setProfile } = useSession();
  const me = session?.profile ?? null;
  const o = useOrder(slug, { atTable: true });
  const router = useRouter();
  const params = useSearchParams();
  const toast = useToast();
  const [tab, setTabValue] = useState<Tab>((TABS as readonly string[]).includes(params.get("tab") ?? "") ? (params.get("tab") as Tab) : "menu");
  const [seat, setSeat] = useState<Seat | null | undefined>(undefined);
  const [bill, setBill] = useState<MyBill | null>(null);
  const [mine, setMine] = useState<MyOrders | null>(null);
  const [wishes, setWishes] = useState<Wish[]>([]);
  const [people, setPeople] = useState<Person[]>([]);
  const [chats, setChats] = useState<Chat[]>([]);
  const [chatId, setChatId] = useState<number | null>(Number(params.get("chat")) || null);
  const [messages, setMessages] = useState<Message[]>([]);
  const [draft, setDraft] = useState("");
  const [win, setWin] = useState<Win>(null);
  const [wishPick, setWishPick] = useState<number | null>(null);
  const [orderOpen, setOrderOpen] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  // a window's own refusal (leave, wish, gift): kept apart from `error`, which every successful reload clears, so the
  // reason stays in the window until it is closed (CLEAR ERRORS). Example: Make a wish without a nickname said nothing.
  const [winError, setWinError] = useState<string | null>(null);
  const sending = useRef(false);

  const id = o.place?.id ?? null;
  const here = !!seat && id !== null && seat.idBusiness === id;

  const load = useCallback(async () => {
    try {
      const s = await placeSvc.seat();
      setSeat(s);
      if (!s || id === null || s.idBusiness !== id) return;
      const [b, m, w, p, c] = await Promise.all([table.bill(id), orders.mine(), table.wishes(id), table.people(id), table.chats(id)]);
      setBill(b); setMine(m); setWishes(w); setPeople(p); setChats(c); setError(null);
    } catch (e) { setError(tableErrorKey(errorCode(e))); }
  }, [placeSvc, table, orders, id]);
  useEffect(() => { void load(); const h = setInterval(() => void load(), 20_000); return () => clearInterval(h); }, [load]);

  const loadMessages = useCallback(async () => {
    if (!chatId) { setMessages([]); return; }
    try { setMessages(await table.messages(chatId)); } catch { /* the chat may have ended: the list says so */ }
  }, [table, chatId]);
  useEffect(() => { void loadMessages(); }, [loadMessages]);
  useEffect(() => {   // live: a message or a chat change at this place
    if (!here || id === null) return;
    return table.watch(id, () => { void loadMessages(); void table.chats(id).then(setChats, () => {}); });
  }, [here, id, table, loadMessages]);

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

  return {
    o, seat, here, tab, setTab: (x: Tab) => { setTabValue(x); setOrderOpen(false); setChatId(x === "chat" ? chatId : null); },
    // giftReady: my orders are loaded, so the gift card can tell unused, wished, gifted and used apart (before, it said
    // "unused" with Make a wish for a moment while loading)
    giftReady: mine !== null, bill, inviteLink, waiting, wishes, myWish, giftThisMonth, people, chats, chatOf, chat, messages, draft, setDraft,
    win, wishPick, setWishPick, error, winError, busy, orderOpen, retry: load, back: () => router.push("/"),
    openOrder: () => setOrderOpen(true), closeOrder: () => setOrderOpen(false),
    openChat: (c: Chat) => { setChatId(c.id); setTabValue("chat"); }, closeChat: () => setChatId(null),
    openWin: (w: Win) => { setWinError(null); setWishPick(null); setWin(w); }, closeWin: () => { setWin(null); setWinError(null); },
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
    answer: (c: Chat, yes: boolean) => id !== null && run(async () => { await table.answerChat(id, c.id, yes); if (yes) setChatId(c.id); }, yes ? undefined : "declined"),
    block: (c: Chat) => id !== null && run(async () => { await table.block(id, null, c.id); setChatId(null); }, "blocked"),
    send: async () => {
      const body = draft.trim();
      if (!body || !chat || id === null) return;
      if (await run(() => table.send(id, chat.id, body))) { setDraft(""); void loadMessages(); }
    },
  };
}
export type TableState = ReturnType<typeof useTable>;
