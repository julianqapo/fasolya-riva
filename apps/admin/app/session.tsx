"use client";
// apps/admin/app/session.tsx — who is signed in on this device: an admin (admin_user, linked to this email login by
// admin_sign_in), or nobody. Read when the app opens, then every minute; a login the database no longer takes (an admin
// switched off or deleted, an expired login) signs this device out (supabase/admin.ts) and the guard shows the login. When it
// could not be read (no internet), it says so with Try again (gate.tsx), never the login page. Data only through
// useAdminServices(). No JSX but the provider.
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { useAdminServices } from "@fasolya/services/admin-services";
import type { AdminSession } from "@fasolya/services/admin";
import { errorCode } from "@fasolya/services/errors";
import { resetUnseen } from "./admin-shell.tsx";

type Value = { session: AdminSession | null; ready: boolean; failed: string | null; retry: () => void;
  setSession: (s: AdminSession) => void; signOut: () => Promise<void> };
const Ctx = createContext<Value | null>(null);

export function SessionProvider({ children }: { children: ReactNode }) {
  const { auth, push } = useAdminServices();
  const [session, setSessionState] = useState<AdminSession | null>(null);
  const [ready, setReady] = useState(false);
  const [failed, setFailed] = useState<string | null>(null);
  const asked = useRef(0);
  const read = useCallback(() => {
    const n = ++asked.current;
    setFailed(null);
    auth.current().then(
      (s) => { if (n === asked.current) { setSessionState(s); setReady(true); } },
      (e) => { if (n === asked.current) setFailed(errorCode(e)); },
    );
  }, [auth]);
  useEffect(() => { read(); }, [read]);
  useEffect(() => auth.onChange((s) => { asked.current++; setFailed(null); if (!s) resetUnseen(); setSessionState(s); setReady(true); }), [auth]);
  useEffect(() => {
    if (!failed) return;
    const on = () => read();
    window.addEventListener("online", on);
    return () => window.removeEventListener("online", on);
  }, [failed, read]);
  // while signed in: asked again every minute and when the app comes back to the front, so an admin switched off or deleted
  // is sent to the login within a minute even on a page that reads nothing by itself (Settings). No answer (no internet)
  // changes nothing: only the database's "not an admin" signs out (supabase/admin.ts).
  const signedIn = !!session;
  useEffect(() => {
    if (!signedIn) return;
    const look = () => {
      if (document.visibilityState !== "visible") return;
      const n = asked.current;
      auth.current().then((s) => { if (n === asked.current && !s) { resetUnseen(); setSessionState(null); } }, () => undefined);
    };
    const h = setInterval(look, 60_000);
    window.addEventListener("focus", look); document.addEventListener("visibilitychange", look);
    return () => { clearInterval(h); window.removeEventListener("focus", look); document.removeEventListener("visibilitychange", look); };
  }, [signedIn, auth]);
  const value = useMemo<Value>(() => ({
    session, ready, failed, retry: read,
    setSession: (s) => { asked.current++; setFailed(null); setSessionState(s); setReady(true); },
    // this device stops getting the admin's notifications first (a signed-out laptop must not show alerts), then signs out
    async signOut() { asked.current++; resetUnseen(); await push.forget().catch(() => undefined); await auth.signOut(); },
  }), [session, ready, failed, read, auth, push]);
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useSession(): Value {
  const v = useContext(Ctx);
  if (!v) throw new Error("useSession needs <SessionProvider> (providers.tsx)");
  return v;
}
