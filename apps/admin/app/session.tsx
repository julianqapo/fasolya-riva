"use client";
// apps/admin/app/session.tsx — who is signed in on this device: an admin (admin_user, linked to this email login by
// admin_sign_in), or nobody. Read once when the app opens; a login the database no longer takes (an admin switched off, an
// expired login) signs this device out (supabase/admin.ts) and the guard shows the login. When it could not be read (no
// internet), it says so with Try again (gate.tsx), never the login page. Data only through useAdminServices(). No JSX but the provider.
import { createContext, useCallback, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import { useAdminServices } from "@fasolya/services/admin-services";
import type { AdminSession } from "@fasolya/services/admin";
import { errorCode } from "@fasolya/services/errors";

type Value = { session: AdminSession | null; ready: boolean; failed: string | null; retry: () => void;
  setSession: (s: AdminSession) => void; signOut: () => Promise<void> };
const Ctx = createContext<Value | null>(null);

export function SessionProvider({ children }: { children: ReactNode }) {
  const { auth, push } = useAdminServices();
  const [session, setSessionState] = useState<AdminSession | null>(null);
  const [ready, setReady] = useState(false);
  const [failed, setFailed] = useState<string | null>(null);
  const read = useCallback(() => {
    setFailed(null);
    auth.current().then((s) => { setSessionState(s); setReady(true); }, (e) => setFailed(errorCode(e)));
  }, [auth]);
  useEffect(() => { read(); }, [read]);
  useEffect(() => auth.onChange((s) => { setSessionState(s); setReady(true); }), [auth]);
  const value = useMemo<Value>(() => ({
    session, ready, failed, retry: read,
    setSession: (s) => { setSessionState(s); setReady(true); },
    // this device stops getting the admin's notifications first (a signed-out laptop must not show alerts), then signs out
    async signOut() { await push.forget().catch(() => undefined); await auth.signOut(); },
  }), [session, ready, failed, read, auth, push]);
  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useSession(): Value {
  const v = useContext(Ctx);
  if (!v) throw new Error("useSession needs <SessionProvider> (providers.tsx)");
  return v;
}
