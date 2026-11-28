"use client";
// apps/staff/app/session.tsx — who is signed in on this device, for every staff page: the session from the login
// service, kept current when the person signs in or out or the login is taken away (STAFF TOKEN RULE). Pages read it
// with useSession(); signing out goes through it, and first makes the cloud forget this device's push (push.ts: forget), so
// a signed-out tablet gets nobody's notifications.
import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import { useServices } from "@fasolya/services/services";
import type { StaffSession } from "@fasolya/services/auth";
import { setBusinessZone } from "@fasolya/services/zone";

type Value = { session: StaffSession | null; ready: boolean; signOut: () => Promise<void> };
const SessionContext = createContext<Value | null>(null);

export function SessionProvider({ children }: { children: ReactNode }) {
  const { auth, push } = useServices();
  const [session, setSession] = useState<StaffSession | null>(null);
  const [ready, setReady] = useState(false);
  useEffect(() => {
    let live = true;
    // the business's time zone is set before any page sees the session, so no page draws a time in the device's zone
    const take = (s: StaffSession | null) => { setBusinessZone(s?.business.timeZone ?? null); setSession(s); setReady(true); };
    auth.current().then((s) => { if (live) take(s); }, () => { if (live) setReady(true); });
    const stop = auth.onChange(take);
    return () => { live = false; stop(); };
  }, [auth]);
  const value = useMemo<Value>(() => ({ session, ready, signOut: async () => { await push.forget(); await auth.signOut(); } }), [session, ready, auth, push]);
  return <SessionContext.Provider value={value}>{children}</SessionContext.Provider>;
}

export function useSession(): Value {
  const v = useContext(SessionContext);
  if (!v) throw new Error("useSession needs <SessionProvider> around the app");
  return v;
}
