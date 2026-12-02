"use client";
// shared/ui/appearance.tsx — the user's theme choice while the app runs: which theme is shown, switching it, and
// "Automatic" following the device live (CLAUDE.md section 6, Themes). The choice is remembered on this device for
// the next first frame (boot.ts); saving it on the user's account (color_mode: set_my_theme, update_my_profile) is the page's job,
// through onChoose, because views never touch services.
import { createContext, useContext, useEffect, useMemo, useSyncExternalStore, type ReactNode } from "react";
import { useStored } from "./stored.ts";
import { resolveTheme, type Theme, type ThemeList } from "./theme.ts";
export { savedMode, choiceFor } from "./theme.ts";
import { STORAGE } from "./boot.ts";

import type { AppearanceChoice } from "./theme.ts";
export type { AppearanceChoice };

type AppearanceValue = {
  list: ThemeList;
  choice: AppearanceChoice;
  theme: Theme;
  choose: (choice: AppearanceChoice) => void;
};

const AppearanceContext = createContext<AppearanceValue | null>(null);

/** The device's light or dark setting, live. */
function useDeviceDark(): boolean {
  return useSyncExternalStore(
    (cb) => { const m = matchMedia("(prefers-color-scheme: dark)"); m.addEventListener("change", cb); return () => m.removeEventListener("change", cb); },
    () => matchMedia("(prefers-color-scheme: dark)").matches,
    () => false);
}

export function AppearanceProvider({ list, initial = "automatic", onChoose, children }: {
  list: ThemeList; initial?: AppearanceChoice; onChoose?: (choice: AppearanceChoice) => void; children: ReactNode;
}) {
  const [stored, store] = useStored(STORAGE.appearance, JSON.stringify({ theme: initial }));
  const choice: AppearanceChoice = (() => {
    try { return (JSON.parse(stored) as { theme?: string }).theme ?? initial; } catch { return initial; }
  })();
  const deviceDark = useDeviceDark();
  const theme = resolveTheme(list, choice === "automatic" ? null : choice, choice === "automatic" ? "system" : "light", deviceDark);

  // the first pass after loading uses the built page's fallback; boot.ts already drew the right theme, so the
  // attribute is only touched once the remembered choice is known, never flashing the fallback
  const hydrated = useSyncExternalStore(() => () => {}, () => true, () => false);
  useEffect(() => { if (hydrated) document.documentElement.setAttribute("data-theme", theme.id); }, [hydrated, theme.id]);

  const value = useMemo<AppearanceValue>(() => ({
    list, choice, theme,
    choose(next) {
      store(JSON.stringify({ theme: next }));
      onChoose?.(next);
    },
  }), [list, choice, theme, onChoose, store]);

  return <AppearanceContext.Provider value={value}>{children}</AppearanceContext.Provider>;
}

export function useAppearance(): AppearanceValue {
  const v = useContext(AppearanceContext);
  if (!v) throw new Error("useAppearance needs <AppearanceProvider> around the app");
  return v;
}
