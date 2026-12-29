// apps/staff/app/(shared)/staff/staff.logic.ts — the Staff page's state and actions, as designed in
// parked/apple-design/studio.html: the team (owner first), the one picked (the first until one is tapped) with "Can log
// in" and what they may do, each switch saved at once (update_staff, set_staff_permission); and the windows (ADD AND CHANGE
// IN A WINDOW): add a person (username and password), edit one (username, a new password), remove one. Data only through
// useServices(). The password typed is sent once and kept nowhere in the app. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, EVERY_PAGE, withTimeout } from "@fasolya/services/errors";
import { passwordChecks, passwordProblem, type StaffData, type StaffMember } from "@fasolya/services/staff";
import { useToast } from "@fasolya/ui/components/Toast";
import { useSession } from "../../session.tsx";
import { staffHelp } from "./staff.help.ts";
import { usePageAllowed } from "../../allowed.tsx";
import { useOnReturn } from "../../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "WEAK_PASSWORD", "USERNAME_TAKEN", "ADMIN_LOCKED", "PERMISSION_NOT_HELD", "NOT_FOUND", "NAME_REQUIRED",
  "PASSWORD_REQUIRED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE", "DATABASE_AWAY", "DATABASE_BUSY", "CLOUD_UNREACHABLE", "EMERGENCY_CLOSED"];
export const errorKey = (code: string) => (KNOWN.includes(code) || EVERY_PAGE.includes(code) ? `error.${code}` : "error.UNKNOWN");

type Win = { kind: "person"; person: StaffMember | null } | { kind: "remove"; person: StaffMember };

/** The permissions in the order the detail column lists them, each under its title: orders, bills, stock, money, setup. Codes from sql access_list;
 *  write_off_bill and give_discount are not listed: retired, 'corrections' writes off and discounts (ONE WRITE-OFF PERMISSION
 *  RULE, 0261, 0262). */
export const GROUPS: { id: string; codes: string[] }[] = [
  { id: "orders", codes: ["take_orders", "cancel_order_line", "online_orders"] },
  { id: "bills", codes: ["take_payment", "cancel_payment", "corrections"] },
  { id: "stock", codes: ["receive_stock", "stock_loss", "pay_suppliers", "cancel_supplier_payment"] },
  { id: "money", codes: ["expenses", "cancel_expense", "cash_drawer", "cancel_cash_drawer", "view_reports", "advanced_reports"] },
  { id: "setup", codes: ["manage_menu", "manage_places", "manage_customers", "manage_printers", "grant_permissions", "hybrid"] },
];

export function useStaff(t: T) {
  // faded buttons and the line "Your login can't: …", the same on every staff page (allowed.tsx)
  usePageAllowed(staffHelp);
  const { db } = useServices();
  const { session } = useSession();
  const toast = useToast();
  const [data, setData] = useState<StaffData | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [picked, setPicked] = useState<number | null>(null);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const setBusyNow = useCallback((v: boolean) => { busyRef.current = v; setBusy(v); }, []);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState({ username: "", password: "", isActive: true });
  const [saving, setSaving] = useState<string | null>(null);   // the switch being saved ("active" or a permission id)
  const savingRef = useRef<string | null>(null);
  const asked = useRef(0);
  const hasData = useRef(false);

  const load = useCallback(async (quiet = false) => {
    const n = ++asked.current;
    if (!quiet) { setLoadError(null); setData(null); hasData.current = false; }
    try {
      const next = await withTimeout(db.staff.load());
      if (n !== asked.current) return;
      hasData.current = true; setData(next); setLoadError(null);
    } catch (e) { if (n === asked.current && (!quiet || !hasData.current)) setLoadError(errorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void load(); }, [load]);

  const shown = useMemo(() => data?.staff ?? [], [data]);
  const canLogIn = useMemo(() => shown.filter((x) => x.isActive).length, [shown]);
  // the detail column: the person tapped, else the first one (a large screen and a tablet)
  const current = shown.find((x) => x.id === picked) ?? shown[0] ?? null;
  const pick = useCallback((id: number | null) => setPicked(id), []);

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w);
    if (w.kind === "person") setForm({ username: w.person?.username ?? "", password: "", isActive: w.person?.isActive ?? true });
  }, []);
  const finishClose = useCallback(() => { setWin(null); setForm((f) => ({ ...f, password: "" })); }, []);
  const close = useCallback(() => { if (!busyRef.current) finishClose(); }, [finishClose]);

  const savePerson = useCallback(async (removed = false) => {
    if (busyRef.current) return;
    if (win?.kind === "remove") {
      const p = win.person;
      setBusyNow(true); setProblem(null);
      try {
        await withTimeout(db.staff.update(p, { username: p.username, password: null, isActive: p.isActive, removed: true }));
        toast(t("toast.removed", { name: p.username })); setPicked(null); finishClose(); await load(true);
      } catch (e) { const c = errorCode(e); setProblem(c); if (c === "NOT_FOUND") void load(true); } finally { setBusyNow(false); }
      return;
    }
    if (win?.kind !== "person") return;
    const username = form.username.trim().toLowerCase();
    if (!username) return setProblem("NAME_REQUIRED");
    const p = win.person;
    if (!p && !form.password) return setProblem("PASSWORD_REQUIRED");
    if (form.password && passwordProblem(form.password)) return setProblem("WEAK_PASSWORD");
    setBusyNow(true); setProblem(null);
    try {
      if (p) await withTimeout(db.staff.update(p, { username, password: form.password || null, isActive: p.isActive, removed }));
      else { const id = await withTimeout(db.staff.add(username, form.password)); setPicked(id); }
      toast(t(removed ? "toast.removed" : p ? "toast.saved" : "toast.added", { name: username }));
      if (removed) setPicked(null);
      finishClose(); await load(true);
    } catch (e) { const c = errorCode(e); setProblem(c); if (c === "NOT_FOUND") void load(true); } finally { setBusyNow(false); }
  }, [win, form, db, toast, t, finishClose, load, setBusyNow]);

  // a switch in the detail column is saved at once ("it works at once"); one at a time, so a double tap is one change.
  // A refusal shows as a toast with its reason, and the switch stays as the database has it.
  const flip = useCallback(async (which: string, work: () => Promise<unknown>, message: string) => {
    if (savingRef.current) return;
    savingRef.current = which; setSaving(which);
    try { await withTimeout(work()); toast(message); }
    catch (e) { toast(t(errorKey(errorCode(e))), "danger"); }
    finally { await load(true); savingRef.current = null; setSaving(null); }
  }, [toast, t, load]);
  const setActive = useCallback((p: StaffMember, on: boolean) => void flip("active",
    () => db.staff.update(p, { username: p.username, password: null, isActive: on, removed: false }),
    t(on ? "toast.on" : "toast.off", { name: p.username })), [flip, db, t]);
  const setPermission = useCallback((p: StaffMember, id: number, name: string, on: boolean) => void flip(String(id),
    () => db.staff.setPermission(p.id, id, on), t(on ? "toast.perm_on" : "toast.perm_off", { perm: name, name: p.username })), [flip, db, t]);

  // read again quietly when the page may have missed changes (on-return.ts: back to the front, network back, shop PC back)
  useOnReturn(() => { void load(true); });
  return {
    // the business's link name, typed at sign-in with the username (owner, 2026-12-06: the owner could not tell a waiter what to type)
    slug: session?.business.slug ?? null,
    loading: data === null && loadError === null, loadError, retry: () => void load(), data,
    shown, canLogIn, picked, pick, back: () => setPicked(null), current,
    win, origin, open, close, busy, problem,
    form, pwChecks: passwordChecks(form.password), setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    savePerson, saving, setActive, setPermission,
  };
}
export type StaffState = ReturnType<typeof useStaff>;
