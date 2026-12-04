// apps/customer/app/alerts.logic.ts — what waits for the customer, shown by the bell on every page (CLAUDE.md section 8,
// The bell): a debt a place asks them to confirm (list_my_debts), someone at their restaurant asking to chat and a chat
// someone accepted (list_my_chats, where they sit now: get_my_seat), and a gift wish someone gifted (list_my_orders).
// Read when a page opens (showing the last count meanwhile), every 30 seconds after, and live while they sit at a table (chat changes). An accepted chat and a
// gift show once: what was seen is remembered on this device. Answering removes the card. Data only through
// useCustomerServices().
"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { errorCode } from "@fasolya/services/errors";

/** The refusals a card's answer can get, each with its own words (app/i18n/); any other is UNKNOWN, never a raw key. */
const KNOWN = ["OFFLINE", "TIMEOUT", "NOT_FOUND", "NO_PERMISSION", "CUSTOMER_INACTIVE", "INVALID_VALUE", "NOT_SEATED", "CHAT_UNAVAILABLE",
  "DEBT_ALREADY_ANSWERED"];
const alertErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
import type { Chat, Debt, Seat } from "@fasolya/services/customer";
import { useToast } from "@fasolya/ui/components/Toast";
import { useSession } from "./session.tsx";
import { typeOf } from "../business-types/index.ts";

export type Alert =
  | { kind: "debt"; key: string; debt: Debt }
  | { kind: "chat"; key: string; chat: Chat; seat: Seat }
  | { kind: "chatok"; key: string; chat: Chat; seat: Seat }
  | { kind: "gift"; key: string; idBusiness: number; slug: string; product: Record<string, string> | null; at: string; table: string | null };

const SEEN = "fasolya:alerts-seen";
// the last alerts read, kept while the app is open: every page builds its own top bar, and the bell used to start at
// zero on each one and blink back on after its read (owner, 2026-11-29); now it shows what it had while it reads again
let last: Alert[] = [];
const seen = (): string[] => { try { return JSON.parse(localStorage.getItem(SEEN) ?? "[]"); } catch { return []; } };

export function useAlerts(t: (k: string, v?: Record<string, string | number>) => string) {
  const { account, table, orders, place } = useCustomerServices();
  const { session } = useSession();
  const router = useRouter();
  const toast = useToast();
  const [alerts, setAlerts] = useState<Alert[]>(() => last);
  useEffect(() => { last = alerts; }, [alerts]);
  const [open, setOpen] = useState(false);
  const busy = useRef(false);
  const signedIn = !!session?.profile;

  const load = useCallback(async () => {
    if (!signedIn) { setAlerts([]); return; }
    try {
      const [debts, seat, mine] = await Promise.all([account.debts(), place.seat(), orders.mine()]);
      const chats = seat && typeOf(seat.type)?.table ? await table.chats(seat.idBusiness).catch(() => [] as Chat[]) : [];
      const done = seen();
      const slugOf = (id: number) => mine.places.find((p) => p.id === id)?.slug ?? seat?.slug ?? "";
      setAlerts([
        ...debts.filter((d) => d.status === "pending").map<Alert>((d) => ({ kind: "debt", key: `d${d.id}`, debt: d })),
        ...chats.filter((c) => c.status === "requested" && !c.askedByMe).map<Alert>((c) => ({ kind: "chat", key: `c${c.id}`, chat: c, seat: seat! })),
        ...chats.filter((c) => c.status === "accepted" && c.askedByMe && !done.includes(`a${c.id}`))
          .map<Alert>((c) => ({ kind: "chatok", key: `a${c.id}`, chat: c, seat: seat! })),
        ...mine.waiting.filter((w) => w.isGiftWish && w.status === "approved" && !done.includes(`g${w.group}`))
          .map<Alert>((w) => ({ kind: "gift", key: `g${w.group}`, idBusiness: w.idBusiness, slug: slugOf(w.idBusiness),
            product: (w.lines[0]?.product as Record<string, string> | null) ?? null, at: w.createdAt, table: w.gifterTable })),
      ]);
    } catch { /* the bell keeps what it had; the next try comes in 30 seconds */ }
  }, [signedIn, account, place, orders, table]);

  useEffect(() => { void load(); const h = setInterval(() => void load(), 30_000); return () => clearInterval(h); }, [load]);
  // live while seated: a chat request shows the moment it is sent
  const seatId = useRef<number | null>(null);
  useEffect(() => {
    if (!signedIn) return;
    let stop = () => {};
    void place.seat().then((s) => { if (s && typeOf(s.type)?.table) { seatId.current = s.idBusiness; stop = table.watch(s.idBusiness, () => void load()); } }, () => {});
    return () => stop();
  }, [signedIn, place, table, load]);

  const markSeen = (key: string) => { try { localStorage.setItem(SEEN, JSON.stringify([...seen(), key].slice(-200))); } catch { /* private mode */ } };
  const drop = (key: string) => setAlerts((a) => a.filter((x) => x.key !== key));

  /** The card's main answer (Confirm, Accept, Open chat, See your table) or its second (Deny, Decline). */
  const answer = useCallback(async (a: Alert, yes: boolean) => {
    if (busy.current) return;
    busy.current = true;
    try {
      if (a.kind === "debt") { await account.answerDebt(a.debt, yes); toast(t(yes ? "alert.debt_confirmed" : "alert.debt_denied")); drop(a.key); }
      else if (a.kind === "chat") {
        await table.answerChat(a.seat.idBusiness, a.chat.id, yes); drop(a.key);
        if (yes) { setOpen(false); router.push(`/${a.seat.slug}/table?tab=chat&chat=${a.chat.id}`); } else toast(t("alert.declined"));
      } else if (a.kind === "chatok") { markSeen(a.key); drop(a.key); setOpen(false); router.push(`/${a.seat.slug}/table?tab=chat&chat=${a.chat.id}`); }
      else { markSeen(a.key); drop(a.key); setOpen(false); router.push(`/${a.slug}/table?tab=gifts`); }
    } catch (e) { toast(t(alertErrorKey(errorCode(e))), "danger"); void load(); }
    finally { busy.current = false; }
  }, [account, table, router, toast, t, load]);

  return { alerts, count: alerts.length, open, toggle: () => { setOpen((o) => !o); if (!open) void load(); }, close: () => setOpen(false), answer };
}
export type AlertsState = ReturnType<typeof useAlerts>;
