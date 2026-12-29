// apps/staff/app/setup/setup.logic.ts — the shop PC's setup page (CLAUDE.md section 2, Installation and pairing): where this
// PC stands, read from the PC itself every few seconds while something is on its way (the owner's answer, the copy of the
// business); a staff member asking for it with their own login; asking again after the owner said no; and, once ready,
// the way to the login; on a PC switched off (or whose business moved back to the cloud), starting it again with the owner's
// login (TRYING HYBRID AGAIN), after being told what never reached the cloud; and, on a PC with several network cards, which
// one the tablets reach it on; and, on a PC whose program is too old to copy the business, Update now at the PC (the owner chooses, from a tablet; at the PC itself no login is needed:
// shop-pc/server/src/network/network.ts). Data only through useServices(). No JSX.
"use client";
import { useCallback, useEffect, useRef, useState, type FormEvent } from "react";
import { useServices } from "@fasolya/services/services";
import { DbError, errorCode, withTimeout } from "@fasolya/services/errors";
import type { SetupStatus } from "@fasolya/services/shop-pc";
import { askAndroidApp } from "@fasolya/ui/android-app";
import { useStored } from "@fasolya/ui/stored";
import { useOnReturn } from "../on-return.ts";

/** Codes this page has its own words for; anything else shows error.UNKNOWN. */
const KNOWN = ["WRONG_LOGIN", "WRONG_LOGIN_OWNER", "LOGIN_BLOCKED", "LOGIN_SLOWED", "STAFF_INACTIVE", "BUSINESS_CLOSED", "LOGIN_UNAVAILABLE", "INVALID_VALUE", "ALREADY_PAIRED",
  "SERVER_REPLACED", "LOCAL_NOT_EMPTY", "CLOUD_UNREACHABLE", "CLOCK_WRONG", "CLOUD_LOGIN_REFUSED", "FIELDS_REQUIRED", "OWNER_FIELDS_REQUIRED", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "EMERGENCY_CLOSED", "TIMEOUT", "OWNER_ONLY",
  "OTHER_PAGE", "UNSENT_CHANGES", "PC_OLDER", "NO_UPDATE", "LOGIN_AGAIN", "UPDATE_BAD_SIGNATURE", "UPDATE_BAD_PACKAGE", "UPDATE_NOT_FOUND", "UPDATE_DISK_FULL", "DISK_FULL", "UPDATE_NOT_SAVED", "UPDATE_POSTGRES_FAILED",
  "PAYMENTS_IN_PROGRESS"];
export const setupErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
/** While one of these, the page reads the PC again every 3 seconds: something is on its way. Not asked yet, too: a request whose
 *  answer was lost, or a PC started before the internet, is told by the cloud later where it stands. */
const MOVING: SetupStatus["stage"][] = ["unpaired", "waiting", "approved", "preparing"];

export function useSetup() {
  const { db } = useServices();
  const [status, setStatus] = useState<SetupStatus | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [slug, setSlug] = useStored("fasolya:login-slug", "");
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [blockedMinutes, setBlockedMinutes] = useState(0);
  const sending = useRef(false);   // one tap = one request
  // TRYING HYBRID AGAIN: the form opens on a tap (it erases this PC), with the owner's own username and password
  const [againOpen, setAgainOpen] = useState(false);
  // signing this PC out of its business: opens inline on a tap, wiping this PC and leaving it unpaired
  const [signOutOpen, setSignOutOpen] = useState(false);
  // the network card: its own error and the card being saved, apart from the forms above
  const [netError, setNetError] = useState<string | null>(null);
  const [netBusy, setNetBusy] = useState(false);
  const [notYet, setNotYet] = useState(false);   // Check now: the owner has not switched yet
  const [netOpen, setNetOpen] = useState(false);   // once chosen, the choice is one line until Change opens it again

  const asked = useRef(0);
  const load = useCallback(async () => {
    const n = ++asked.current;
    try {
      const next = await withTimeout(db.shopPc.setupStatus());
      if (n === asked.current) { setStatus(next); setLoadError(null); }
    } catch (e) { if (n === asked.current) setLoadError(setupErrorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void load(); }, [load]);
  // a stage that is not read every few seconds (asked again, switched off) is read when the page comes back to the front
  useOnReturn(() => void load());
  const stage = status?.stage;
  const offerAgain = !!status?.startAgain;
  // the asking form's error and password go with the form, also when the page goes on by itself
  useEffect(() => {
    if (!stage) return;
    setAgainOpen(false); setSignOutOpen(false);
    if (stage !== "unpaired") { setError(null); setPassword(""); }
  }, [stage]);
  useEffect(() => {
    // a PC that may start again is read every 3 seconds too: its count of changes never sent comes in the background; a
    // ready PC too: its photos follow the tables, with their own bar (IMAGE SYNC RULE), and the emergency door's state
    if (!stage || (!MOVING.includes(stage) && !offerAgain && stage !== "ready")) return;
    // every second while copying, so the percentage keeps rising; every 3 while it waits for the owner
    const h = setInterval(() => void load(), stage === "preparing" ? 1000 : 3000);
    return () => clearInterval(h);
  }, [stage, offerAgain, load]);

  const ask = useCallback(async (e?: FormEvent) => {
    e?.preventDefault();
    if (sending.current) return;
    if (!slug.trim() || !username.trim() || !password) { setError("error.FIELDS_REQUIRED"); return; }
    sending.current = true; setBusy(true); setError(null);
    try {
      const next = await db.shopPc.ask(slug, username, password);
      asked.current++; setStatus(next); setLoadError(null);
      setPassword("");
    } catch (x) {
      const code = errorCode(x);
      setError(setupErrorKey(code));
      setBlockedMinutes(code === "LOGIN_BLOCKED" && x instanceof DbError && x.retryAt ? Math.max(1, Math.ceil((x.retryAt.getTime() - Date.now()) / 60_000)) : 0);
    } finally {
      sending.current = false; setBusy(false);
    }
  }, [db, slug, username, password]);

  /** Empties this PC and asks again, as the owner; `confirm` once the changes never sent were shown. */
  const startAgain = useCallback(async (confirm: boolean) => {
    if (sending.current) return;
    if (!username.trim() || !password) { setError("error.OWNER_FIELDS_REQUIRED"); return; }
    sending.current = true; setBusy(true); setError(null);
    try {
      const next = await withTimeout(db.shopPc.startAgain(username, password, confirm), 125_000);   // the database is rebuilt: up to two minutes
      asked.current++; setStatus(next); setLoadError(null);
      setPassword(""); setAgainOpen(false);
    } catch (x) {
      const code = errorCode(x);
      setError(setupErrorKey(code === "WRONG_LOGIN" ? "WRONG_LOGIN_OWNER" : code));
      setBlockedMinutes(code === "LOGIN_BLOCKED" && x instanceof DbError && x.retryAt ? Math.max(1, Math.ceil((x.retryAt.getTime() - Date.now()) / 60_000)) : 0);
    } finally {
      sending.current = false; setBusy(false);
    }
  }, [db, username, password]);

  /** Signs this PC out of its business, wiping its database and photos and leaving it unpaired. */
  const signOutPc = useCallback(async (confirm: boolean) => {
    if (sending.current) return;
    const needsLogin = status?.signOut?.needsLogin ?? true;
    if (needsLogin && (!username.trim() || !password)) { setError("error.OWNER_FIELDS_REQUIRED"); return; }
    sending.current = true; setBusy(true); setError(null);
    try {
      const next = await withTimeout(db.shopPc.signOutPc(needsLogin ? { username, password, confirm } : { confirm }), 125_000);
      asked.current++; setStatus(next); setLoadError(null);
      setPassword(""); setSignOutOpen(false);
    } catch (x) {
      const code = errorCode(x);
      setError(setupErrorKey(code === "WRONG_LOGIN" ? "WRONG_LOGIN_OWNER" : code));
      setBlockedMinutes(code === "LOGIN_BLOCKED" && x instanceof DbError && x.retryAt ? Math.max(1, Math.ceil((x.retryAt.getTime() - Date.now()) / 60_000)) : 0);
    } finally {
      sending.current = false; setBusy(false);
    }
  }, [db, status?.signOut?.needsLogin, username, password]);

  /** The network card tablets reach this PC on. At the PC itself no login is needed; from a tablet, the owner
   *  (OWNER_ONLY: the page says so; LOGIN_AGAIN: the page offers Log in). */
  const chooseNetwork = useCallback(async (card: string) => {
    if (sending.current) return;
    sending.current = true; setNetBusy(true); setNetError(null);
    try { const next = await withTimeout(db.shopPc.chooseNetwork(card)); asked.current++; setStatus(next); setLoadError(null); setNetOpen(false); }
    catch (x) {
      const code = errorCode(x);
      setNetError(code === "LOGIN_AGAIN" || code === "INVALID_VALUE" || code === "OWNER_ONLY" || code === "CLOUD_UNREACHABLE" ? `network.error.${code}` : setupErrorKey(code));
      if (code === "INVALID_VALUE") void load();   // the card went away: show the cards there are now
    } finally { sending.current = false; setNetBusy(false); }
  }, [db, load]);

  /** Check now (Approved): the PC asks the cloud whether the owner switched to it. Still approved = not yet, and it says so. */
  const check = useCallback(async () => {
    if (sending.current) return;
    sending.current = true; setBusy(true); setError(null); setNotYet(false);
    try {
      const st = await withTimeout(db.shopPc.check());
      asked.current++; setStatus(st); setLoadError(null); setNotYet(st.stage === "approved" && !st.problem);
    } catch (x) { setError(setupErrorKey(errorCode(x))); }
    finally { sending.current = false; setBusy(false); }
  }, [db]);

  // Update now on a PC too old to copy the business: `updating` until the PC answers without that version waiting (it started
  // it, or the version did not start and the one before is back)
  const [updating, setUpdating] = useState(false);
  const waits = !!status?.update;
  useEffect(() => { if (!waits) setUpdating(false); }, [waits]);
  const update = useCallback(async () => {
    if (sending.current) return;
    sending.current = true; setUpdating(true); setError(null);
    try { await db.shopPc.updateThisPc(); }
    catch (x) {
      setUpdating(false);
      const code = errorCode(x);
      if (code !== "OWNER_ONLY") setError(setupErrorKey(code));   // OWNER_ONLY: the PC works by now, and the page shows that
      void load();
    } finally { sending.current = false; }
  }, [db, load]);

  // the Android app is named under the address only once there is one to download (owner, 2026-12-22)
  const [androidApp, setAndroidApp] = useState(false);
  const tablets = stage === "ready" || stage === "approved";
  useEffect(() => (tablets ? askAndroidApp(process.env.NEXT_PUBLIC_SUPABASE_URL, null, (app) => setAndroidApp(!!app)) : undefined), [tablets]);

  const startOver = useCallback(async () => {
    if (sending.current) return;   // one tap = one request
    sending.current = true; setBusy(true); setError(null);
    try { const next = await withTimeout(db.shopPc.startOver()); asked.current++; setStatus(next); setLoadError(null); }
    catch (x) { setError(setupErrorKey(errorCode(x))); }
    finally { sending.current = false; setBusy(false); }
  }, [db]);

  return {
    status, loadError, retry: () => void load(), slug, setSlug: (v: string) => { setSlug(v); setError(null); },
    username, setUsername: (v: string) => { setUsername(v); setError(null); }, password, setPassword: (v: string) => { setPassword(v); setError(null); },
    showPassword, toggleShow: () => setShowPassword((v) => !v), busy, error, blockedMinutes, ask, startOver, check, notYet, update, updating,
    againOpen, openAgain: () => { if (sending.current) return; setAgainOpen(true); setSignOutOpen(false); setPassword(""); setBlockedMinutes(0); setError(null); }, startAgain,
    signOutOpen, openSignOut: () => { if (sending.current) return; setSignOutOpen(true); setAgainOpen(false); setPassword(""); setBlockedMinutes(0); setError(null); }, closeSignOut: () => { if (sending.current) return; setSignOutOpen(false); setPassword(""); setBlockedMinutes(0); setError(null); }, signOutPc,
    androidApp, netError, netBusy, chooseNetwork, netOpen, openNetwork: () => { setNetOpen(true); setNetError(null); },
  };
}
export type SetupState = ReturnType<typeof useSetup>;
