"use client";
// apps/staff/app/staff-install.tsx — the staff app's install state (shared/ui/install-state.tsx) with this app's name and,
// for a hybrid business on its cloud address, the line that says where to install it to take orders (CLAUDE.md section 6,
// Install guide: an app installed from the cloud address can only view). On an Android device it also offers Fasolya's own Android
// app (shared/ui/android-app.ts), which keeps working when the internet is down: only where there is a shop PC for it to reach (this page is
// on one, or the business works on one), never on the emergency page (there is no internet to download with).
import { useEffect, useState, type ReactNode } from "react";
import { InstallProvider, type AndroidApp } from "@fasolya/ui/install-state";
import { androidAppVersion, isAndroid } from "@fasolya/ui/install";
import { askAndroidApp } from "@fasolya/ui/android-app";
import { useT } from "@fasolya/ui/language";
import { isolate } from "@fasolya/ui/i18n";
import { TYPE } from "../business-types/current.ts";
import { useSession } from "./session.tsx";
import { onShopPc } from "./local-address.ts";

export function StaffInstall({ children }: { children: ReactNode }) {
  const { session } = useSession();
  const t = useT();
  // on the shop PC itself the app is already installed from the right address: no note
  const note = session?.business.syncType === "hybrid" && !onShopPc()
    ? t("install.local").replace("{address}", isolate(`${session.business.slug}.local.fasolya.com`)) : undefined;
  const android = useAndroidApp(session?.business.syncType === "hybrid");
  return <InstallProvider appName={TYPE.appName} note={note} android={android}>{children}</InstallProvider>;
}

/** The Android app this device can take, asked once: null until the answer, without internet, or when there is none. */
function useAndroidApp(hybrid: boolean): AndroidApp | null {
  const [app, setApp] = useState<AndroidApp | null>(null);
  useEffect(() => {
    const wanted = isAndroid({ ua: navigator.userAgent, touchPoints: navigator.maxTouchPoints ?? 0 }) && (hybrid || onShopPc()) && window.location.protocol === "https:";
    if (!wanted) { setApp(null); return; }
    return askAndroidApp(process.env.NEXT_PUBLIC_SUPABASE_URL, androidAppVersion(navigator.userAgent), setApp);
  }, [hybrid]);
  return app;
}
