"use client";
// apps/customer/app/session.tsx — who is signed in on this device, for every customer page: the email and, once made,
// the customer's account (get_my_profile), kept current when they sign in or out. Pages read it with useSession().
// Saving choices: the theme goes on the account too (update_my_profile: theme_id, color_mode), so it follows the person
// to any device (CLAUDE.md section 6, Themes); the language stays on the device (the account has no language field).
import { createContext, useCallback, useContext, useEffect, useMemo, useRef, useState, type ReactNode } from "react";
import { useCustomerServices } from "@fasolya/services/customer-services";
import type { CustomerSession, Profile } from "@fasolya/services/customer";
import { savedFields, useAppearance, type AppearanceChoice } from "@fasolya/ui/appearance";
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

/** What the theme and language pickers call: the theme is saved on the account when signed in (a failure keeps the
 *  device's choice and is retried with the next change: the device still shows what the person chose). */
export function useSaveChoices() {
  const { profile } = useCustomerServices();
  const { session, setProfile } = useSession();
  const me = session?.profile;
  return useMemo(() => ({
    theme: (choice: AppearanceChoice) => {
      if (!me) return;
      const f = savedFields(themes, choice);
      if (f.theme_id === me.themeId && f.color_mode === me.colorMode) return;   // already saved (the account's own theme, applied)
      const next: Profile = { ...me, themeId: f.theme_id, colorMode: f.color_mode };
      setProfile(next);
      void profile.update({ name: next.name, nickname: next.nickname, themeId: next.themeId, colorMode: next.colorMode }).catch(() => {});
    },
    language: () => {},
  }), [me, profile, setProfile]);
}

/** On signing in, the account's saved theme becomes the device's (Sara's theme follows her to any device). Placed
 *  inside the appearance provider (providers.tsx). */
export function AccountTheme() {
  const { session } = useSession();
  const seen = useRef<string | null>(null);
  const appearance = useAppearance();
  useEffect(() => {
    const p = session?.profile;
    if (!p || seen.current === p.id) return;
    seen.current = p.id;
    const choice = p.colorMode === "system" || !p.themeId ? "automatic" : p.themeId;
    if (choice !== appearance.choice) appearance.choose(choice);
  }, [session, appearance]);
  return null;
}
