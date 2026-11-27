// apps/staff/app/(shared)/staff/staff.logic.ts — the Staff page's state and actions: the team (owner first), the one
// picked with what they may do, and the windows (ADD AND CHANGE IN A WINDOW): add a staff member (username and password),
// change one (username, a new password, active, remove), and their permissions (switches, saved together). Data only
// through useServices(). The password typed is sent once and kept nowhere in the app. No JSX.
"use client";
import { useCallback, useEffect, useMemo, useState } from "react";
import { useServices } from "@fasolya/services/services";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import { passwordProblem, type StaffData, type StaffMember } from "@fasolya/services/staff";
import { useStored } from "@fasolya/ui/stored";
import { useToast } from "@fasolya/ui/components/Toast";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Codes this page has its own words for (or the shared ones); anything else shows error.UNKNOWN. */
const KNOWN = ["INVALID_VALUE", "WEAK_PASSWORD", "USERNAME_TAKEN", "ADMIN_LOCKED", "PERMISSION_NOT_HELD", "NOT_FOUND", "NAME_REQUIRED",
  "PASSWORD_REQUIRED", "NO_PERMISSION", "SUBSCRIPTION_EXPIRED", "STAFF_INACTIVE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export type Filter = "all" | "active" | "off";
type Win = { kind: "person"; person: StaffMember | null } | { kind: "permissions"; person: StaffMember };

/** The permissions in groups, so 22 switches read as four short lists. Codes from sql access_list. */
export const GROUPS: { id: string; codes: string[] }[] = [
  { id: "bills", codes: ["take_orders", "cancel_order_line", "take_payment", "cancel_payment", "give_discount", "write_off_bill", "corrections", "online_orders"] },
  { id: "stock", codes: ["receive_stock", "stock_loss", "pay_suppliers", "cancel_supplier_payment"] },
  { id: "money", codes: ["expenses", "cancel_expense", "cash_drawer", "cancel_cash_drawer", "view_reports"] },
  { id: "setup", codes: ["manage_menu", "manage_places", "manage_customers", "manage_printers", "grant_permissions", "hybrid"] },
];

export function useStaff(t: T) {
  const { db } = useServices();
  const toast = useToast();
  const [data, setData] = useState<StaffData | null>(null);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [filter, setFilter] = useState<Filter>("all");
  const [picked, setPicked] = useState<number | null>(null);
  const [win, setWin] = useState<Win | null>(null);
  const [origin, setOrigin] = useState<DOMRect | null>(null);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const [form, setForm] = useState({ username: "", password: "", isActive: true });
  const [held, setHeld] = useState<Set<number>>(new Set());
  const [, setDetailPart] = useStored("fasolya:panel:staff/detail", "open");

  const load = useCallback(async (quiet = false) => {
    if (!quiet) { setLoadError(null); setData(null); }
    try { setData(await withTimeout(db.staff.load())); setLoadError(null); }
    catch (e) { if (!quiet) setLoadError(errorKey(errorCode(e))); }
  }, [db]);
  useEffect(() => { void load(); }, [load]);

  const shown = useMemo(() => (data?.staff ?? []).filter((s) => filter === "all" || (filter === "active") === s.isActive), [data, filter]);
  const counts = useMemo(() => ({ all: data?.staff.length ?? 0, active: data?.staff.filter((s) => s.isActive).length ?? 0,
    off: data?.staff.filter((s) => !s.isActive).length ?? 0 }), [data]);
  const current = data?.staff.find((s) => s.id === picked) ?? null;
  const pick = useCallback((id: number) => { setPicked(id); setDetailPart("open"); }, [setDetailPart]);

  const open = useCallback((w: Win, from: DOMRect | null) => {
    setProblem(null); setOrigin(from); setWin(w);
    if (w.kind === "person") setForm({ username: w.person?.username ?? "", password: "", isActive: w.person?.isActive ?? true });
    else setHeld(new Set(w.person.permissions));
  }, []);
  const close = useCallback(() => { setWin(null); setForm((f) => ({ ...f, password: "" })); }, []);

  const savePerson = useCallback(async (removed = false) => {
    if (win?.kind !== "person") return;
    const username = form.username.trim().toLowerCase();
    if (!username) return setProblem("NAME_REQUIRED");
    const p = win.person;
    if (!p && !form.password) return setProblem("PASSWORD_REQUIRED");
    if (form.password && passwordProblem(form.password)) return setProblem("WEAK_PASSWORD");
    setBusy(true); setProblem(null);
    try {
      if (p) await withTimeout(db.staff.update(p, { username, password: form.password || null, isActive: form.isActive, removed }));
      else { const id = await withTimeout(db.staff.add(username, form.password)); setPicked(id); }
      toast(t(removed ? "toast.removed" : p ? "toast.saved" : "toast.added", { name: username }));
      if (removed) setPicked(null);
      close(); await load(true);
    } catch (e) { setProblem(errorCode(e)); } finally { setBusy(false); }
  }, [win, form, db, toast, t, close, load]);

  // each switch that changed is one set_staff_permission; one refused stops there and says why (the rest stay as saved)
  const savePermissions = useCallback(async () => {
    if (win?.kind !== "permissions") return;
    const p = win.person;
    const before = new Set(p.permissions);
    const changes = (data?.permissions ?? []).filter((x) => before.has(x.id) !== held.has(x.id));
    setBusy(true); setProblem(null);
    try {
      for (const x of changes) await withTimeout(db.staff.setPermission(p.id, x.id, held.has(x.id)));
      toast(t("toast.permissions", { name: p.username })); close(); await load(true);
    } catch (e) { setProblem(errorCode(e)); await load(true); } finally { setBusy(false); }
  }, [win, data, held, db, toast, t, close, load]);

  return {
    loading: data === null && loadError === null, loadError, retry: () => void load(), data,
    shown, counts, filter, setFilter, picked, pick, back: () => setPicked(null), current,
    win, origin, open, close, busy, problem,
    form, setForm: <K extends keyof typeof form>(k: K, v: (typeof form)[K]) => { setForm((f) => ({ ...f, [k]: v })); setProblem(null); },
    savePerson, held, toggle: (id: number, on: boolean) => setHeld((h) => { const n = new Set(h); if (on) n.add(id); else n.delete(id); return n; }),
    savePermissions,
  };
}
export type StaffState = ReturnType<typeof useStaff>;
