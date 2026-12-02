"use client";
// apps/customer/app/session.tsx — who is signed in on this device, for every customer page: the email and, once made,
// the customer's account (get_my_profile), kept current when they sign in or out. Pages read it with useSession().
// Saving choices: the theme goes on the account too (update_my_profile: color_mode), so it follows the person
// to any device (CLAUDE.md section 6, Themes), and the language too (set_my_customer_language, 0199).
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import type { CustomerSession, Profile } from "@fasolya/services/customer";
import { choiceFor, savedMode, useAppearance, type AppearanceChoice } from "@fasolya/ui/appearance";
import { useLanguage } from "@fasolya/ui/language";
import themes from "../themes/index.ts";

type Value = {
  session: CustomerSession | null;
  /** A link to the customer's own photo (signed for an hour: the bucket is private), when they chose one. */
  photoUrl: string | null;
  ready: boolean;
  signOut: () => Promise<void>;
  /** After the name step or a profile change: the account as it is now. */
  setProfile: (p: Profile) => void;
};
const SessionContext = createContext<Value | null>(null);

export function SessionProvider({ children }: { children: ReactNode }) {
  const { auth, account, push } = useCustomerServices();
  const [session, setSession] = useState<CustomerSession | null>(null);
  const [photoUrl, setPhotoUrl] = useState<string | null>(null);
  const [ready, setReady] = useState(false);
  useEffect(() => {
    let live = true;
    auth.current().then((s) => { if (live) { setSession(s); setReady(true); } }, () => { if (live) setReady(true); });
    const stop = auth.onChange((s) => { setSession(s); setReady(true); });
    return () => { live = false; stop(); };
  }, [auth]);
  const path = session?.profile?.photoChoice === "own" ? session.profile.photoPath : null;
  useEffect(() => {
    if (!path) { setPhotoUrl(null); return; }
    let live = true;
    account.photoUrl(path).then((u) => { if (live) setPhotoUrl(u); }, () => {});
    return () => { live = false; };
  }, [account, path]);
  const setProfile = useCallback((p: Profile) => setSession((s) => (s ? { ...s, profile: p } : s)), []);
  // signing out: the cloud forgets this device first, so the next person on this phone never gets the last one's notifications
  const value = useMemo<Value>(() => ({ session, photoUrl, ready, signOut: async () => { await push.forget(); await auth.signOut(); }, setProfile }),
    [session, photoUrl, ready, auth, push, setProfile]);
  return <SessionContext.Provider value={value}>{children}</SessionContext.Provider>;
}

export function useSession(): Value {
  const v = useContext(SessionContext);
  if (!v) throw new Error("useSession needs <SessionProvider> around the app");
  return v;
}

/** What the theme and language pickers call: each is saved on the account when signed in (color_mode, language; a
 *  failure keeps the device's choice and is retried with the next change: the device still shows what the person chose). */
export function useSaveChoices() {
  const { profile } = useCustomerServices();
  const { session, setProfile } = useSession();
  const me = session?.profile;
  return useMemo(() => ({
    theme: (choice: AppearanceChoice) => {
      if (!me) return;
      const mode = savedMode(themes, choice);
      if (mode === me.colorMode) return;   // already saved (the account's own look, applied)
      const next: Profile = { ...me, colorMode: mode };
      setProfile(next);
      void profile.update({ name: next.name, nickname: next.nickname, colorMode: next.colorMode }).catch(() => {});
    },
    language: (language: NonNullable<Profile["language"]>) => {
      if (!me || language === me.language) return;   // already saved (the account's own language, applied)
      setProfile({ ...me, language });
      void profile.setLanguage(language).catch(() => {});
    },
  }), [me, profile, setProfile]);
}

/** On signing in, the account's saved theme and language become the device's (Sara's choices follow her to any device);
 *  a language never chosen leaves the device's. Placed inside the appearance and language providers (providers.tsx). */
export function AccountTheme() {
  const { session } = useSession();
  const seen = useRef<string | null>(null);
  const appearance = useAppearance();
  const lang = useLanguage();
  useEffect(() => {
    const p = session?.profile;
    if (!p || seen.current === p.id) return;
    seen.current = p.id;
    const choice = choiceFor(themes, p.colorMode);
    if (choice !== appearance.choice) appearance.choose(choice);
    if (p.language && p.language !== lang.language) lang.setLanguage(p.language);
  }, [session, appearance, lang]);
  return null;
}
