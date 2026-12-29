"use client";
// apps/admin/app/settings/settings.logic.ts — the admin app's Settings: who may open it (admin_list_admins; add one with
// admin_add_admin, switch one off with admin_disable_admin or delete one with admin_delete_admin, never oneself and never
// support@fasolya.com), where the alert emails go (admin_list_alert_emails;
// admin_add_alert_email, admin_remove_alert_email), this device's notifications (admin-push.ts), and what every admin did,
// newest first, 20 at a time (admin_list_actions). Every change carries its reason, kept on admin_action, and asks for a new
// code when the last is older than 10 minutes (fresh-code.tsx). Each change is safe to try again: the database answers
// "already" and saves nothing. Through useAdminServices(). No JSX.
import { useCallback, useEffect, useRef, useState } from "react";
import { useAdminServices } from "@fasolya/services/admin-services";
import type { Admin, AlertEmail } from "@fasolya/services/admin";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import { useToast } from "@fasolya/ui/components/Toast";
import { usePaged } from "../paged.ts";
import { useAdminPush } from "../admin-push.ts";
import { CANCELLED, useFreshCode } from "../fresh-code.tsx";
import { useOnReturn } from "../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

const KNOWN = ["NO_PERMISSION", "EMAIL_LOGIN_NEEDED", "ADMIN_CODE_NEEDED", "LOGIN_AGAIN", "INVALID_VALUE", "NOT_FOUND", "ADMIN_SELF", "ADMIN_KEPT",
  "REASON_REQUIRED", "EMAIL_INVALID", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
const EMAIL = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;   // the screen's first look; fn_admin_text_ok is the real check
export type Win = { kind: "add_admin" } | { kind: "add_email" } | { kind: "disable_admin"; admin: Admin } | { kind: "delete_admin"; admin: Admin }
  | { kind: "remove_email"; email: AlertEmail };

/** One small list read whole (a few admins, a few addresses), with its own Try again. Quiet reload keeps existing rows on failure. */
function useList<R>(read: () => Promise<R[]>) {
  const [rows, setRows] = useState<R[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const asked = useRef(0);
  const hasData = useRef(false);
  const readNow = useRef(read);
  readNow.current = read;
  const load = useCallback((quiet = false) => {
    const n = ++asked.current;
    if (!quiet) { hasData.current = false; setRows(null); setError(null); }
    withTimeout(readNow.current()).then(
      (r) => { if (n === asked.current) { hasData.current = true; setRows(r); setError(null); } },
      (e) => { if (n === asked.current && (!quiet || !hasData.current)) { setRows(null); setError(errorKey(errorCode(e))); } },
    );
  }, []);
  useEffect(() => { load(false); }, [load]);
  return { rows, error, retry: () => load(false), reload: () => load(true) };
}

export function useSettings(t: T) {
  const { db } = useAdminServices();
  const guard = useFreshCode();
  const toast = useToast();
  const push = useAdminPush();
  const admins = useList(() => db.admins());
  const emails = useList(() => db.alertEmails());
  const log = usePaged({}, (offset) => db.actions(offset), errorKey);
  useOnReturn(() => { admins.reload(); emails.reload(); log.reload(); });

  const [win, setWin] = useState<Win | null>(null);
  const [typedEmail, setEmail] = useState("");
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const [problem, setProblem] = useState<string | null>(null);
  const open = (w: Win) => { if (busyRef.current) return; setWin(w); setEmail(""); setReason(""); setProblem(null); };
  const close = () => { if (!busyRef.current) { setWin(null); setProblem(null); } };

  const save = () => {
    if (!win || busyRef.current) return;
    const typed = typedEmail.trim().toLowerCase(), why = reason.trim();
    const needsEmail = win.kind === "add_admin" || win.kind === "add_email";
    if (needsEmail && !EMAIL.test(typed)) { setProblem(errorKey("EMAIL_INVALID")); return; }
    if (why.length < 3) { setProblem(errorKey("REASON_REQUIRED")); return; }
    const w = win;
    busyRef.current = true; setBusy(true); setProblem(null);
    guard(async () => {
      const done = await withTimeout(w.kind === "add_admin" ? db.addAdmin(typed, why)
        : w.kind === "add_email" ? db.addAlertEmail(typed, why)
        : w.kind === "disable_admin" ? db.disableAdmin(w.admin.id, why)
        : w.kind === "delete_admin" ? db.deleteAdmin(w.admin.id, why)
        : db.removeAlertEmail(w.email.id, why));
      toast(t(done.already ? `done.${w.kind}.already` : `done.${w.kind}`));
      setWin(null);
      if (w.kind === "add_admin" || w.kind === "disable_admin" || w.kind === "delete_admin") admins.reload(); else emails.reload();
      log.reload();
    }).catch((e) => { const c = errorCode(e); if (c !== CANCELLED) setProblem(errorKey(c)); })
      .finally(() => { busyRef.current = false; setBusy(false); });
  };

  return {
    admins, emails, push,
    log: { rows: log.rows, loading: log.loading, error: log.error, retry: log.retry, paging: log.paging(t) },
    win, open, close, email: typedEmail, setEmail, reason, setReason, busy, problem, save,
  };
}
export type SettingsState = ReturnType<typeof useSettings>;
