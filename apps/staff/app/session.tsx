"use client";
// apps/staff/app/session.tsx — who is signed in on this device, for every staff page: the session from the login
// service, kept current when the person signs in or out or the login is taken away (STAFF TOKEN RULE). Pages read it
// with useSession(); signing out goes through it, and first makes the cloud forget this device's push (push.ts: forget), so
// a signed-out tablet gets nobody's notifications. AccountChoices keeps the look and the language on the person's own
// staff row (color_mode, language).
import { createContext, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { choiceFor, savedMode, useAppearance } from "@fasolya/ui/appearance";
import { useLanguage } from "@fasolya/ui/language";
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

/** The look and the language follow the person, not the tablet (CLAUDE.md section 6, CHOICES EVERYWHERE, REMEMBERED): on
 *  signing in, their saved color_mode and language become this device's; a choice they make afterwards is saved on their
 *  own staff row. A language never chosen (null) leaves the device's as it is, and is saved only once they pick one. If a
 *  save fails (offline, or the cloud address of a business working on its shop PC) the device keeps the choice and the
 *  next change tries again. Example: Sara picks Dark and Kurdish on the bar tablet; Omar signs in there next and gets his
 *  own Light and Arabic. */
export function AccountChoices() {
  const { session } = useSession();
  const { auth } = useServices();
  const appearance = useAppearance();
  const lang = useLanguage();
  const who = useRef<string | null>(null), saved = useRef<string | null>(null);
  const whoLang = useRef<string | null>(null), savedLang = useRef<string | null>(null);
  useEffect(() => {
    if (!session) { whoLang.current = null; return; }
    const me = `${session.idBusiness}:${session.idStaff}`;
    if (whoLang.current !== me) {   // just signed in: the account's language wins; none chosen keeps the device's
      whoLang.current = me; savedLang.current = session.language ?? lang.language;
      if (session.language && session.language !== lang.language) lang.setLanguage(session.language);
      return;
    }
    const now = lang.language;
    if (now === savedLang.current) return;
    const before = savedLang.current;
    savedLang.current = now;   // one save per change
    auth.saveLanguage(now).catch(() => { if (savedLang.current === now) savedLang.current = before; });
  }, [session, lang, auth]);
  useEffect(() => {
    if (!session) { who.current = null; return; }
    const me = `${session.idBusiness}:${session.idStaff}`;
    if (who.current !== me) {   // just signed in: the account's look wins over what the device showed
      who.current = me; saved.current = session.colorMode;
      const choice = choiceFor(appearance.list, session.colorMode);
      if (choice !== appearance.choice) appearance.choose(choice);
      return;
    }
    const mode = savedMode(appearance.list, appearance.choice);
    if (mode === saved.current) return;
    const before = saved.current;
    saved.current = mode;   // one save per change, even if this runs again before the reply
    auth.saveColorMode(mode).catch(() => { if (saved.current === mode) saved.current = before; });
  }, [session, appearance, auth]);
  return null;
}
