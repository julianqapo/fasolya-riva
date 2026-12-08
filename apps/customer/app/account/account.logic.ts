// apps/customer/app/account/account.logic.ts — Account: the customer's own details and choices, kept on their account so
// they follow them to any device. Their picture (Fasolya's illustration, their own photo made small WebP first, or none:
// CUSTOMER PHOTO RULE), name and nickname (update_my_profile), theme (light, dark, automatic) and language, the phones
// and addresses a delivery uses (the city from the city list: CITY LIST RULE), the debts a place asks them to confirm
// (DEBT CONFIRMATION RULE; a "confirm this debt" notification opens /account?window=debts), notifications on this device
// (customer-push.ts), installing the app (the shared install window), chat on or off (CUSTOMER CHAT RULE point 0) and the people they blocked, deleting the account (CUSTOMER ACCOUNT DELETION RULE), Log out.
// Each change is saved at once. Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { DbError, errorCode } from "@fasolya/services/errors";
import type { Address, Contact, Debt } from "@fasolya/services/customer";
import { useToast } from "@fasolya/ui/components/Toast";
import { toWebp } from "@fasolya/ui/to-webp";
import { useAppearance } from "@fasolya/ui/appearance";
import { useLanguage } from "@fasolya/ui/language";
import type { Language } from "@fasolya/ui/i18n";
import { useInstall } from "@fasolya/ui/install-state";
import { useSession } from "../session.tsx";
import { useCustomerPush } from "../customer-push.ts";
import { useNewContact } from "../contact.logic.ts";
import { canDelete, emailMatches } from "./delete-confirm.ts";

const KNOWN = ["OFFLINE", "TIMEOUT", "INVALID_VALUE", "NOT_FOUND", "NO_PERMISSION", "CUSTOMER_INACTIVE", "PHOTO_NOT_UPLOADED", "UPLOAD_FAILED",
  "IMAGE_UNREADABLE", "IMAGE_TOO_BIG", "DEBT_ALREADY_ANSWERED", "ORDER_ACTIVE", "NAME_REQUIRED", "NICKNAME_LONG", "PHONE_REQUIRED", "ADDRESS_REQUIRED"];
export const accountErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Window = null | "profile" | "name" | "language" | "phones" | "addresses" | "debts" | "blocks" | "delete";

export function useAccount(t: (k: string, v?: Record<string, string | number>) => string) {
  const { account, profile: profiles } = useCustomerServices();
  const { session, setProfile, signOut } = useSession();
  const toast = useToast();
  const router = useRouter();
  const me = session?.profile ?? null;
  const [win, setWin] = useState<Window>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [contacts, setContacts] = useState<Contact[]>([]);
  const [addresses, setAddresses] = useState<Address[]>([]);
  const [debts, setDebts] = useState<Debt[]>([]);
  const [blocks, setBlocks] = useState<{ id: number; nickname: string }[]>([]);
  const [name, setName] = useState(me?.name ?? "");
  const [nickname, setNickname] = useState(me?.nickname ?? "");
  // Delete my account: the email typed and "I understand" ticked, both cleared each time the window opens (delete-confirm.ts)
  const [deleteEmail, setDeleteEmail] = useState("");
  const [deleteSure, setDeleteSure] = useState(false);
  const [deleteTyping, setDeleteTyping] = useState(false);   // "not your email" waits until they leave the field, never mid-word
  const sending = useRef(false);
  const appearance = useAppearance();
  const { language, setLanguage } = useLanguage();
  const push = useCustomerPush();
  const install = useInstall();
  // a notification's link opens its window: "Confirm this debt" → /account?window=debts (push-sender/message.ts)
  useEffect(() => { if (new URLSearchParams(window.location.search).get("window") === "debts") setWin("debts"); }, []);

  const loadLists = useCallback(async () => {
    try {
      const [c, a, d, b] = await Promise.all([account.contacts(), account.addresses(), account.debts(), account.blocks()]);
      setContacts(c); setAddresses(a); setDebts(d); setBlocks(b);
    } catch (e) { toast(t(accountErrorKey(errorCode(e))), "danger"); }
  }, [account, toast, t]);
  useEffect(() => { void loadLists(); }, [loadLists]);
  useEffect(() => { if (win === "name" && me) { setName(me.name); setNickname(me.nickname ?? ""); } }, [win]);   // eslint-disable-line react-hooks/exhaustive-deps
  const fresh = useNewContact(win === "addresses");   // the new phone or address being typed (shared with the order: contact.logic.ts)

  /** One request at a time; a failure shows in the open window and keeps what was typed. */
  const run = useCallback(async (work: () => Promise<void>, done?: string) => {
    if (sending.current) return false;
    sending.current = true; setBusy(true); setError(null);
    try { await work(); if (done) toast(t(done)); return true; }
    catch (e) { setError(accountErrorKey(e instanceof DbError ? e.code : errorCode(e))); return false; }
    finally { sending.current = false; setBusy(false); }
  }, [toast, t]);

  return {
    me, win, theme: appearance.choice, setTheme: (c: string) => appearance.choose(c), themes: appearance.list.themes, language,
    setLanguage: (l: Language) => { setLanguage(l); setWin(null); }, open: (w: Window) => { setError(null); if (w === "delete") { setDeleteEmail(""); setDeleteSure(false); setDeleteTyping(false); } setWin(w); }, close: () => setWin(null), busy, error,
    push, install, contacts, addresses, debts, pendingDebts: debts.filter((d) => d.status === "pending"), blocks,
    name, setName, nickname, setNickname, fresh,
    deleteEmail, setDeleteEmail, deleteSure, setDeleteSure, canDelete: canDelete(deleteEmail, me?.email, deleteSure),
    deleteEmailWrong: !deleteTyping && deleteEmail.trim() !== "" && !emailMatches(deleteEmail, me?.email), setDeleteTyping,

    saveProfile: () => run(async () => {
      if (!me) return;
      if (!name.trim()) throw new DbError("NAME_REQUIRED");
      if (nickname.trim().length > 30) throw new DbError("NICKNAME_LONG");
      const next = { ...me, name: name.trim(), nickname: nickname.trim() || null };
      await profiles.update({ name: next.name, nickname: next.nickname, colorMode: next.colorMode });
      setProfile(next); setWin("profile");   // back to the photo window it was opened from
    }, "saved"),
    pickPhoto: (file: File) => run(async () => {
      if (!me) return;
      const webp = await toWebp(file).catch((e: { code?: string }) => { throw new DbError(e?.code ?? "IMAGE_UNREADABLE"); });
      if (webp.size > 1_048_576) throw new DbError("IMAGE_TOO_BIG");
      const r = await account.setPhoto("own", webp);
      setProfile({ ...me, ...r });
    }, "photo_saved"),
    setPhoto: (choice: "default" | "none") => run(async () => {
      if (!me) return;
      const r = await account.setPhoto(choice);
      setProfile({ ...me, ...r });
    }, choice === "none" ? "photo_removed" : "photo_default"),

    addPhone: () => run(async () => { setContacts(await fresh.savePhone()); }, "phone_added"),
    removePhone: (id: number) => run(async () => { await account.removeContact(id); setContacts(await account.contacts()); }),
    addAddress: () => run(async () => { setAddresses(await fresh.saveAddress()); }, "address_added"),
    removeAddress: (id: number) => run(async () => { await account.removeAddress(id); setAddresses(await account.addresses()); }),
    answerDebt: (d: Debt, confirm: boolean) => run(async () => { await account.answerDebt(d, confirm); setDebts(await account.debts()); },
      confirm ? "debt_confirmed" : "debt_denied"),
    setChat: (on: boolean) => run(async () => {
      if (!me) return;
      await account.setChat(on);
      setProfile({ ...me, enableChat: on });
    }, on ? "chat_turned_on" : "chat_turned_off"),
    unblock: (id: number) => run(async () => { await account.unblock(id); setBlocks(await account.blocks()); }, "unblocked"),
    deleteAccount: () => run(async () => {
      if (!canDelete(deleteEmail, me?.email, deleteSure)) return;   // the button is off until then; a stray call does nothing
      await account.deleteAccount(); router.replace("/login");
    }),
    logOut: async () => { await signOut(); router.replace("/login"); },
  };
}
export type AccountState = ReturnType<typeof useAccount>;
