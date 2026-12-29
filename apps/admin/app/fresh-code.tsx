"use client";
// apps/admin/app/fresh-code.tsx — "Confirm it's you": every admin change needs a code typed in the last 10 minutes
// (fn_admin_login, ADMIN_CODE_NEEDED; owner, 2026-12-20). A change refused for it opens this window, which sends a new code
// to the admin's email at once; once the code is typed, the SAME request is sent again, with its same request key, so a
// change is never saved twice (REQUEST KEY RULE). Closing the window cancels the change (CANCELLED: the page says nothing).
// Why: an admin login reaches every business; a laptop left open can read, but cannot change anything without the mailbox.
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type FormEvent, type ReactNode } from "react";
import { ShieldCheck, TriangleAlert } from "lucide-react";
import { useAdminServices } from "@fasolya/services/admin-services";
import { DbError, errorCode } from "@fasolya/services/errors";
import { latinDigits } from "@fasolya/ui/i18n";
import { useLanguage, useT } from "@fasolya/ui/language";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { Modal } from "@fasolya/ui/components/Modal";
import { Button } from "@fasolya/ui/components/Button";
import { Input } from "@fasolya/ui/components/Input";
import { Icon } from "@fasolya/ui/components/Icon";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { APP_WORDS } from "./words.ts";
import { freshWindows } from "./fresh-code-help.ts";
import { useSession } from "./session.tsx";
import styles from "./fresh-code.module.css";

type Guard = <R>(work: () => Promise<R>) => Promise<R>;
const Ctx = createContext<Guard | null>(null);
const RESEND_AFTER = 60;   // Supabase sends one code a minute per email
const KNOWN = ["WRONG_CODE", "LOGIN_BLOCKED", "CODE_TOO_SOON", "EMAIL_LIMIT", "SIGNUPS_CLOSED", "CODE_REQUIRED", "LOGIN_AGAIN", "NO_PERMISSION", "EMAIL_LOGIN_NEEDED", "OFFLINE", "TIMEOUT"];

/** The code a cancelled change rejects with: the admin closed the window, so the page shows nothing. */
export const CANCELLED = "CANCELLED";

export function FreshCodeProvider({ children }: { children: ReactNode }) {
  const { auth } = useAdminServices();
  const { session } = useSession();
  const { language } = useLanguage();
  const t = useT(APP_WORDS);
  const touch = useLayoutClass() !== "desktop";
  const [open, setOpen] = useState(false);
  const [code, setCode] = useState("");
  const [busy, setBusy] = useState(false);
  const busyRef = useRef(false);
  const sendingCode = useRef(false);
  const sendAsked = useRef(0);
  const verifySeq = useRef(0);
  const [error, setError] = useState<string | null>(null);
  const [resendIn, setResendIn] = useState(0);
  const waiting = useRef<{ done: () => void; cancel: () => void } | null>(null);

  useEffect(() => {
    if (resendIn <= 0) return;
    const h = setTimeout(() => setResendIn((n) => n - 1), 1000);
    return () => clearTimeout(h);
  }, [resendIn]);
  // session ended (logged out or disabled) while this window was open: close and cancel any waiting write
  useEffect(() => {
    if (session) return;
    sendAsked.current++;
    verifySeq.current++;
    sendingCode.current = false;
    busyRef.current = false;
    setOpen(false);
    setBusy(false);
    setError(null);
    const w = waiting.current;
    waiting.current = null;
    w?.cancel();
  }, [session]);
  const fail = (e: unknown) => { const c = errorCode(e); setError(KNOWN.includes(c) ? `error.${c}` : "error.UNKNOWN"); };
  const send = useCallback(() => {
    if (sendingCode.current) return;
    sendingCode.current = true;
    const n = ++sendAsked.current;
    setError(null);
    auth.sendFreshCode(language).then(
      () => { if (n === sendAsked.current) setResendIn(RESEND_AFTER); },
      (e) => { if (n === sendAsked.current) fail(e); },
    ).finally(() => { if (n === sendAsked.current) sendingCode.current = false; });
  }, [auth, language]);

  const guard = useCallback<Guard>(async (work) => {
    try { return await work(); }
    catch (e) {
      if (!(e instanceof DbError && e.code === "ADMIN_CODE_NEEDED")) throw e;
      // one window at a time: a second change asked meanwhile waits for the same code
      await new Promise<void>((done, cancel) => {
        const before = waiting.current;
        waiting.current = { done: () => { before?.done(); done(); }, cancel: () => { before?.cancel(); cancel(new DbError(CANCELLED)); } };
        if (!before) { setCode(""); setOpen(true); send(); }
      });
      return work();   // the same request: its key was made before the first try
    }
  }, [send]);

  const confirm = (e?: FormEvent) => {
    e?.preventDefault();
    if (busyRef.current) return;
    if (!/^\d{6}$/.test(code)) { setError("error.CODE_REQUIRED"); return; }
    const v = ++verifySeq.current;
    busyRef.current = true; setBusy(true); setError(null);
    auth.verifyFreshCode(code).then(
      () => { if (v !== verifySeq.current) return; setOpen(false); const w = waiting.current; waiting.current = null; w?.done(); },
      (err) => { if (v === verifySeq.current) fail(err); },
    ).finally(() => { if (v === verifySeq.current) { busyRef.current = false; setBusy(false); } });
  };
  const close = () => {
    if (busyRef.current) return;
    sendAsked.current++;
    verifySeq.current++;
    sendingCode.current = false;
    setOpen(false);
    const w = waiting.current; waiting.current = null; w?.cancel();
  };

  const value = useMemo(() => guard, [guard]);
  return (
    <Ctx.Provider value={value}>
      {children}
      <Modal open={open} onClose={close} title={t("fresh.title")} icon={ShieldCheck} context={t("fresh.context")} closeLabel={t("close")}
        help={{ of: freshWindows.windows.code, t }}
        footer={<Button variant="primary" touch={touch} loading={busy} data-help="fresh-confirm" onClick={() => confirm()}>{t("fresh.confirm")}</Button>}>
        <form className={styles.form} onSubmit={confirm} noValidate>
          <p className={styles.line}>{t("fresh.line")}{session?.email ? <> <strong><bdi dir="ltr">{session.email}</bdi></strong></> : ""}</p>
          <Input className={styles.code} label={t("fresh.code")} inputMode="numeric" autoComplete="one-time-code" dir="ltr" maxLength={6}
            touch={touch} value={code} onChange={(ev) => setCode(latinDigits(ev.target.value).replace(/\D/g, "").slice(0, 6))} autoFocus />
          <Reveal show={!!error} gap={0}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{error ? t(error) : ""}</p></Reveal>
          <button type="button" className={styles.link} data-help="fresh-resend" disabled={resendIn > 0} onClick={send}>
            {resendIn > 0 ? t("fresh.resend_in", { n: resendIn }) : t("fresh.resend")}</button>
        </form>
      </Modal>
    </Ctx.Provider>
  );
}

/** Runs a change; when the database asks for a new code, asks for it, then sends the same change again. */
export function useFreshCode(): Guard {
  const g = useContext(Ctx);
  if (!g) throw new Error("useFreshCode needs <FreshCodeProvider> (providers.tsx)");
  return g;
}
