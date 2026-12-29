// apps/customer/app/account/account.logic.ts — Account: the customer's own details and choices, kept on their account so
// they follow them to any device. Their picture (Fasolya's illustration, their own photo turned, cropped and coloured in
// the shared photo editor, then made small WebP, or none:
// CUSTOMER PHOTO RULE), name and nickname (update_my_profile), theme (light, dark, automatic) and language, the phones
// and addresses a delivery uses (the city from the city list: CITY LIST RULE), the debts a place asks them to confirm
// (DEBT CONFIRMATION RULE; a "confirm this debt" notification opens /account?window=debts) and paying a confirmed one online
// (0319: the payment-gateway cloud function sends them to the provider's page, which sends them back to
// /account?window=debts&place=<business>&paid=<try>; asked once on the way back, never trusted), notifications on this device
// (customer-push.ts), installing the app (the shared install window), chat on or off (CUSTOMER CHAT RULE point 0) and the people they blocked, deleting the account (CUSTOMER ACCOUNT DELETION RULE), Log out.
// How they sign in (PASSKEY SIGN-UP RULE): their passkeys (Face ID or a fingerprint, one per phone; never the last way in)
// and, for an account made with Face ID, adding an email with a 6-digit code.
// Each change is saved at once. Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { newRequestKey } from "@fasolya/services/request-key";
import { checkAmount, latinDigits } from "@fasolya/ui/i18n";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { DbError, errorCode, NO_ANSWER } from "@fasolya/services/errors";
import type { Address, Contact, Debt, Passkey, PayMethod } from "@fasolya/services/customer";
import { useToast } from "@fasolya/ui/components/Toast";
import { NO_EDIT, clamp, renderEdit, type PhotoEdit } from "@fasolya/ui/photo-edit";
import { useAppearance } from "@fasolya/ui/appearance";
import { useLanguage } from "@fasolya/ui/language";
import type { Language } from "@fasolya/ui/i18n";
import { useInstall } from "@fasolya/ui/install-state";
import { useSession } from "../session.tsx";
import { useCustomerPush } from "../customer-push.ts";
import { useNewContact } from "../contact.logic.ts";
import { useShownAgain } from "../shown-again.ts";
import { useOnReturn } from "../on-return.ts";
import { alertsChanged } from "../alerts.logic.ts";
import { clearOrderStorage } from "../order.storage.ts";
import { canDelete, confirmWord, emailMatches } from "./delete-confirm.ts";

const KNOWN = ["OFFLINE", "TIMEOUT", "LOGIN_AGAIN", "INVALID_VALUE", "NOT_FOUND", "NO_PERMISSION", "CUSTOMER_INACTIVE", "PHOTO_NOT_UPLOADED", "UPLOAD_FAILED",
  "IMAGE_UNREADABLE", "IMAGE_TOO_BIG", "DEBT_ALREADY_ANSWERED", "ORDER_ACTIVE", "NAME_REQUIRED", "NICKNAME_REQUIRED", "NICKNAME_LONG", "PHONE_REQUIRED", "ADDRESS_REQUIRED",
  "PASSKEY_CANCELLED", "PASSKEY_ALREADY_ADDED", "PASSKEY_LIMIT", "PASSKEY_UNSUPPORTED", "PASSKEY_UNAVAILABLE", "PASSKEY_FAILED", "LAST_SIGN_IN",
  "EMAIL_INVALID", "EMAIL_TAKEN", "CODE_TOO_SOON", "EMAIL_LIMIT", "SIGNUPS_CLOSED", "WRONG_CODE", "CODE_REQUIRED", "FIELDS_REQUIRED", "LOGIN_BLOCKED", "EMAIL_NOT_CHANGED",
  // paying a debt online (0319, ONLINE PAYMENT GATEWAY RULE point 12)
  "DEBT_NOT_CONFIRMED", "BUSINESS_CLOSED", "SUBSCRIPTION_EXPIRED", "PAYMENTS_OFF", "PAYMENTS_PAUSED", "GATEWAY_CURRENCY", "NOTHING_TO_PAY",
  "PAYMENT_WAITING", "OVERPAY", "NEGATIVE_VALUE", "AMOUNT_DECIMALS", "NUMBER_TOO_BIG", "GATEWAY_UNREACHABLE", "PAYMENTS_UNAVAILABLE", "AMOUNT_REQUIRED",
  "PAYMENT_STARTED", "PAYMENT_TRY_FAILED", "REQUEST_KEY_REUSED"];
/** After these the tap's try is over or already with the provider: the next tap is a new try (as the Bill tab's Pay online). */
const NEW_TAP = ["PAYMENT_WAITING", "PAYMENT_STARTED", "PAYMENT_TRY_FAILED", "GATEWAY_UNREACHABLE"];
export const accountErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Window = null | "profile" | "photo" | "name" | "language" | "phones" | "addresses" | "debts" | "payDebt" | "blocks" | "delete" | "passkeys" | "email";

export function useAccount(t: (k: string, v?: Record<string, string | number>) => string) {
  const { account, profile: profiles, auth, signIn, table } = useCustomerServices();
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
  // Pay a debt online: keep the debt's id (never a stale Debt snapshot) so stillOwed and payMethods stay current after reloads
  const [payingId, setPayingId] = useState<number | null>(null);
  const paying = payingId !== null ? debts.find((d) => d.id === payingId) ?? null : null;
  const [payForm, setPayForm] = useState({ all: true, amount: "", method: "zaincash" as PayMethod });
  const payKey = useRef<string | null>(null);
  const [blocks, setBlocks] = useState<{ id: number; nickname: string }[]>([]);
  const [name, setName] = useState(me?.name ?? "");
  const [nickname, setNickname] = useState(me?.nickname ?? "");
  // Delete my account: the email typed and "I understand" ticked, both cleared each time the window opens (delete-confirm.ts)
  const [deleteEmail, setDeleteEmail] = useState("");
  const [deleteSure, setDeleteSure] = useState(false);
  const [deleteTyping, setDeleteTyping] = useState(false);   // "not your email" waits until they leave the field, never mid-word
  const [passkeys, setPasskeys] = useState<Passkey[] | null>(null);   // null: not read yet, or the project has passkeys off
  const [passkeysError, setPasskeysError] = useState<string | null>(null);
  const passkeysAsked = useRef(0);
  const [canPasskey, setCanPasskey] = useState(false);   // this browser can add one; known after the first draw
  // Add email: the address, then the 6-digit code sent to it (PASSKEY SIGN-UP RULE point 6)
  const [emailStep, setEmailStep] = useState<"email" | "code">("email");
  const [newEmail, setNewEmail] = useState("");
  const [emailCode, setEmailCode] = useState("");
  const sending = useRef(false);
  // the photo picked, as it came (its size once read), its preview and the edit, until Save in the photo window; the edit
  // is drawn into the saved file only at Save (photo-edit.ts renderEdit), so moving and turning stay instant
  const [picked, setPicked] = useState<{ file: File; preview: string; size: { w: number; h: number }; edit: PhotoEdit } | null>(null);
  // its preview link is let go when another photo is picked or the page closes
  useEffect(() => () => { if (picked) URL.revokeObjectURL(picked.preview); }, [picked?.preview]);   // eslint-disable-line react-hooks/exhaustive-deps
  const appearance = useAppearance();
  const { language, setLanguage } = useLanguage();
  const push = useCustomerPush();
  const install = useInstall();
  // a notification's link opens its window: "Confirm this debt" → /account?window=debts (push-sender/message.ts)
  useEffect(() => { if (new URLSearchParams(window.location.search).get("window") === "debts") setWin("debts"); }, []);

  const listsAsked = useRef(0);
  const hasLists = useRef(false);
  const [listsError, setListsError] = useState<string | null>(null);
  const loadLists = useCallback(async (quiet = false) => {
    const n = ++listsAsked.current;
    if (!quiet) setListsError(null);
    try {
      const [c, a, d, b] = await Promise.all([account.contacts(), account.addresses(), account.debts(), account.blocks()]);
      if (n !== listsAsked.current) return;
      hasLists.current = true; setContacts(c); setAddresses(a); setDebts(d); setBlocks(b); setListsError(null);
    } catch (e) {
      if (n !== listsAsked.current) return;
      const k = accountErrorKey(errorCode(e));
      if (!quiet || !hasLists.current) { setListsError(k); toast(t(k), "danger"); }
    }
  }, [account, toast, t]);
  useEffect(() => { void loadLists(); }, [loadLists]);
  useOnReturn(() => { void loadLists(true); });
  // if a reload settled or removed the debt open in payDebt, return to the debts list instead of showing a blank modal
  useEffect(() => {
    if (win === "payDebt" && payingId !== null && !paying) { setPayingId(null); setWin("debts"); }
  }, [win, payingId, paying]);
  // back from the provider's page (?place=<business>&paid=<try>): asked once, never trusting the way back; clean the
  // address only after confirmation settles (not on offline/timeout/gateway unreachable, so a reload retries it)
  const confirmed = useRef(false);
  useEffect(() => {
    const q = new URLSearchParams(window.location.search), place = Number(q.get("place")), paid = Number(q.get("paid"));
    if (confirmed.current || !Number.isSafeInteger(place) || place <= 0 || !Number.isSafeInteger(paid) || paid <= 0) return;
    confirmed.current = true;
    void table.confirmOnline(place, paid).then((r) => {
      window.history.replaceState(null, "", "/account?window=debts");
      toast(
        t(r.status === "paid" ? (r.overpaid ? "debt_pay.overpaid" : "debt_pay.done") : r.status === "failed" ? "debt_pay.failed" : "debt_pay.waiting"),
        r.status === "failed" || (r.status === "paid" && r.overpaid) ? "danger" : undefined,
      );
      void loadLists();
    }, (e) => {
      // the provider did not answer the check: the payment may well be done, and the sweep records it within minutes (0302)
      const code = errorCode(e);
      const transient = NO_ANSWER.includes(code) || code === "GATEWAY_UNREACHABLE";
      if (!transient) window.history.replaceState(null, "", "/account?window=debts");
      toast(t(code === "GATEWAY_UNREACHABLE" ? "debt_pay.waiting" : accountErrorKey(code)), code === "GATEWAY_UNREACHABLE" ? undefined : "danger");
    });
  }, [table, toast, t, loadLists]);
  // the passkeys are read on their own: PASSKEY_UNAVAILABLE means the project has passkeys off; any other error surfaces in the modal with Retry
  const loadPasskeys = useCallback(async () => {
    const n = ++passkeysAsked.current;
    setPasskeysError(null);
    try {
      const list = await signIn.passkeys();
      if (n === passkeysAsked.current) { setPasskeys(list); setPasskeysError(null); }
    } catch (e) {
      if (n !== passkeysAsked.current) return;
      const c = errorCode(e);
      if (c === "PASSKEY_UNAVAILABLE") { setPasskeys(null); setPasskeysError(null); }
      else { setPasskeysError(accountErrorKey(c)); }
    }
  }, [signIn]);
  useEffect(() => { setCanPasskey(auth.passkeySupported()); void loadPasskeys(); }, [auth, loadPasskeys]);
  useEffect(() => { if (win === "name" && me) { setName(me.name); setNickname(me.nickname ?? ""); } }, [win]);   // eslint-disable-line react-hooks/exhaustive-deps
  const fresh = useNewContact(win === "addresses");   // the new phone or address being typed (shared with the order: contact.logic.ts)

  // Back from the provider's page without paying (Pay debt): the phone shows this page as it was left, still busy from the
  // tap that left it (shown-again.ts). It works again, and the debts are read again
  useShownAgain(useCallback(() => { sending.current = false; setBusy(false); void loadLists(); }, [loadLists]));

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
    setLanguage: (l: Language) => { setLanguage(l); setWin(null); },
    close: () => { if (!sending.current) { fresh.reset(); setWin(null); } }, busy, error, listsError, retryLists: () => void loadLists(false),
    open: (w: Window) => {
      if (sending.current) return;
      setError(null);
      if (w === "delete") { setDeleteEmail(""); setDeleteSure(false); setDeleteTyping(false); }
      if (w === "email") { setEmailStep("email"); setNewEmail(""); setEmailCode(""); }
      if (w === "phones" || w === "addresses") fresh.reset();
      if (w === "phones" || w === "addresses" || w === "debts" || w === "blocks") void loadLists(true);
      if (w === "passkeys") void loadPasskeys();
      setWin(w);
    },
    push, install, contacts, addresses, debts,
    openDebts: debts.filter((d) => d.status === "pending" || (d.status === "confirmed" && d.stillOwed > 0)), blocks,
    name, setName, nickname, setNickname, fresh,
    // an account made with Face ID and no email types the Delete button's word instead (delete-confirm.ts: confirmWord)
    deleteEmail, setDeleteEmail, deleteSure, setDeleteSure, canDelete: canDelete(deleteEmail, confirmWord(me, t("delete")), deleteSure),
    deleteEmailWrong: !deleteTyping && deleteEmail.trim() !== "" && !emailMatches(deleteEmail, confirmWord(me, t("delete"))), setDeleteTyping,
    passkeys, passkeysError, retryPasskeys: () => void loadPasskeys(), canPasskey, emailStep, newEmail, setNewEmail, emailCode,
    setEmailCode: (typed: string) => setEmailCode(latinDigits(typed).replace(/\D/g, "").slice(0, 6)),
    emailAgain: () => { setError(null); setEmailStep("email"); setEmailCode(""); },

    saveProfile: () => run(async () => {
      if (!me) return;
      if (!name.trim()) throw new DbError("NAME_REQUIRED");
      if (!nickname.trim()) throw new DbError("NICKNAME_REQUIRED");   // never taken away (update_my_profile, 0291)
      if (nickname.trim().length > 30) throw new DbError("NICKNAME_LONG");
      const next = { ...me, name: name.trim(), nickname: nickname.trim() };
      await profiles.update({ name: next.name, nickname: next.nickname, colorMode: next.colorMode });
      setProfile(next); setWin(null);   // opened from the page's Change name, so back to the page
    }, "saved"),
    picked,
    /** A photo chosen on this device: read once to know it is a picture and its size, then the photo window opens on it. */
    pickPhoto: (file: File) => run(async () => {
      const bitmap = await createImageBitmap(file).catch(() => { throw new DbError("IMAGE_UNREADABLE"); });
      const size = { w: bitmap.width, h: bitmap.height };
      bitmap.close();
      setPicked({ file, preview: URL.createObjectURL(file), size, edit: NO_EDIT });
      setWin("photo");
    }),
    /** Changes the edit of the photo picked, kept inside the photo (clamp). */
    editPhoto: (change: (e: PhotoEdit, w: number, h: number) => PhotoEdit) =>
      setPicked((p) => p && { ...p, edit: clamp(p.size.w, p.size.h, change(p.edit, p.size.w, p.size.h)) }),
    /** Save in the photo window: the edit drawn and made small WebP, saved as their own photo, back to Your profile. */
    savePhoto: () => run(async () => {
      if (!me || !picked) return;
      const webp = await renderEdit(picked.file, picked.edit).catch((e: { code?: string }) => { throw new DbError(e?.code ?? "IMAGE_UNREADABLE"); });
      const r = await account.setPhoto("own", webp);
      setProfile({ ...me, ...r });
      setPicked(null); setWin("profile");
    }, "photo_saved"),
    setPhoto: (choice: "default" | "none") => run(async () => {
      if (!me) return;
      const r = await account.setPhoto(choice);
      setProfile({ ...me, ...r });
    }, choice === "none" ? "photo_removed" : "photo_default"),

    addPhone: () => run(async () => { const list = await fresh.savePhone(); if (list) setContacts(list); else void loadLists(true); }, "phone_added"),
    removePhone: (id: number) => run(async () => { await account.removeContact(id); setContacts(await account.contacts()); }),
    addAddress: () => run(async () => { const list = await fresh.saveAddress(); if (list) setAddresses(list); else void loadLists(true); }, "address_added"),
    removeAddress: (id: number) => run(async () => { await account.removeAddress(id); setAddresses(await account.addresses()); }),
    answerDebt: (d: Debt, confirm: boolean) => run(async () => { await account.answerDebt(d, confirm); setDebts(await account.debts()); alertsChanged(); },
      confirm ? "debt_confirmed" : "debt_denied"),
    paying, payForm, payMethod: paying?.payMethods.includes(payForm.method) ? payForm.method : paying?.payMethods[0] ?? null,
    setPayForm: (p: Partial<typeof payForm>) => { setPayForm((x) => ({ ...x, ...p })); setError(null); },
    /** Pay on a confirmed debt: its own window, from Debts, on all that is still owed. */
    // the tap's key is kept until a payment starts: a "Try again" on another debt or amount is REQUEST_KEY_REUSED, then a new tap
    openPayDebt: (d: Debt) => { if (sending.current) return; setError(null); setPayingId(d.id); setPayForm((x) => ({ ...x, all: true, amount: "" })); setWin("payDebt"); },
    /** Pay with …: the cloud function starts the payment (the database works out what is owed), then the provider's page. */
    payDebt: async () => {
      if (!paying || sending.current) return;
      let typed: number | null = null;
      if (!payForm.all) {
        const r = checkAmount(payForm.amount);   // the shared reader: any language's digits, with specific error codes
        if (!r.ok) { setError(accountErrorKey(r.code === "EMPTY" || r.code === "INVALID" ? "AMOUNT_REQUIRED" : r.code)); return; }
        if (r.value <= 0) { setError(accountErrorKey("NEGATIVE_VALUE")); return; }
        typed = r.value;
      }
      payKey.current ??= newRequestKey();
      sending.current = true; setBusy(true); setError(null);
      try {
        const method = paying.payMethods.includes(payForm.method) ? payForm.method : paying.payMethods[0] ?? "zaincash";
        const r = await account.payDebt(paying, typed, payKey.current, language, method);
        payKey.current = null;
        window.location.assign(r.redirectUrl);   // the provider's own page; it sends the customer back to ?paid=<try>
      } catch (e) {
        const code = e instanceof DbError ? e.code : errorCode(e);
        if (code === "REQUEST_KEY_REUSED" || NEW_TAP.includes(code)) { payKey.current = null; void loadLists(true); }
        setError(accountErrorKey(code)); sending.current = false; setBusy(false);
      }
    },
    setChat: (on: boolean) => run(async () => {
      if (!me) return;
      await account.setChat(on);
      setProfile({ ...me, enableChat: on });
    }, on ? "chat_turned_on" : "chat_turned_off"),
    unblock: (id: number) => run(async () => { await account.unblock(id); setBlocks(await account.blocks()); }, "unblocked"),
    addPasskey: () => run(async () => { await signIn.addPasskey(); setPasskeys(await signIn.passkeys()); }, "passkey_added"),
    // never the last way in: one passkey and no email is refused (LAST_SIGN_IN), here and in the service
    removePasskey: (id: string) => run(async () => { await signIn.removePasskey(id, !!me?.email); setPasskeys(await signIn.passkeys()); }, "passkey_removed"),
    sendEmailCode: () => run(async () => {
      if (!newEmail.trim()) throw new DbError("FIELDS_REQUIRED");
      await signIn.sendEmailCode(newEmail, language); setEmailCode(""); setEmailStep("code");
    }),
    confirmEmail: () => run(async () => {
      if (!/^\d{6}$/.test(emailCode)) throw new DbError("CODE_REQUIRED");
      setProfile(await signIn.confirmEmailCode(newEmail, emailCode)); setWin(null);
    }, "email_added"),
    deleteAccount: () => run(async () => {
      if (!canDelete(deleteEmail, confirmWord(me, t("delete")), deleteSure)) return;   // the button is off until then; a stray call does nothing
      await account.deleteAccount(); clearOrderStorage(); router.replace("/login");
    }),
    logOut: async () => { await signOut(); router.replace("/login"); },
  };
}
export type AccountState = ReturnType<typeof useAccount>;
