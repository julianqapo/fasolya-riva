"use client";
// apps/staff/app/session.tsx — who is signed in on this device, for every staff page: the session from the login
// service, kept current when the person signs in or out or the login is taken away (STAFF TOKEN RULE). Pages read it
// with useSession(); signing out goes through it.
import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import { useServices } from "@fasolya/services/services";
import type { StaffSession } from "@fasolya/services/auth";

type Value = { session: StaffSession | null; ready: boolean; signOut: () => Promise<void> };
const SessionContext = createContext<Value | null>(null);

export function SessionProvider({ children }: { children: ReactNode }) {
  const { auth } = useServices();
  const [session, setSession] = useState<StaffSession | null>(null);
  const [ready, setReady] = useState(false);
  useEffect(() => {
    let live = true;
    auth.current().then((s) => { if (live) { setSession(s); setReady(true); } }, () => { if (live) setReady(true); });
    const stop = auth.onChange((s) => { setSession(s); setReady(true); });
    return () => { live = false; stop(); };
  }, [auth]);
  const value = useMemo<Value>(() => ({ session, ready, signOut: () => auth.signOut() }), [session, ready, auth]);
  return <SessionContext.Provider value={value}>{children}</SessionContext.Provider>;
}

export function useSession(): Value {
  const v = useContext(SessionContext);
  if (!v) throw new Error("useSession needs <SessionProvider> around the app");
  return v;
}
