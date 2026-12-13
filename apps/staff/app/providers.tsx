"use client";
// apps/staff/app/providers.tsx — what every staff page runs inside: Framer Motion loaded the light way (LazyMotion,
// CLAUDE.md section 6; domMax because lists and the navigation move rows with layout animations), the user's theme
// from the business type's list (saved on their own staff row: AccountChoices in session.tsx), the user's language (saved there too), animations that follow the device's reduce motion setting, the toasts, the services
// (services.container.ts), who is signed in (session.tsx), and the guard that shows nothing but the login page to a
// device that is not signed in (auth-gate.tsx); installing the app (staff-install.tsx) and the offline screen
// (shared/ui/components/AppStatus.tsx), on every screen, the login included; on a shop PC, the move back to the cloud
// (shop-pc-move.tsx: orders paused, then "this business works on the cloud now"); on a switched-off shop PC, after a login,
// the changes that never reached the cloud (shop-pc-unsent.tsx); a shop PC that stopped answering, with the emergency
// page's link (shop-pc-emergency.tsx). On a shop PC's address, words with a shop PC form use it (createTranslator: "no answer"
// means the PC there, not the internet).
import { useEffect, useState, useSyncExternalStore, type ReactNode } from "react";
import { LazyMotion, domMax } from "motion/react";
import { AppearanceProvider } from "@fasolya/ui/appearance";
import { LanguageProvider } from "@fasolya/ui/language";
import { ReduceMotionProvider } from "@fasolya/ui/reduce-motion";
import { ToastProvider } from "@fasolya/ui/components/Toast";
import { ServicesProvider } from "@fasolya/services/services";
import themes from "../themes/index.ts";
import { createServices } from "../services.container.ts";
import { AccountChoices, SessionProvider } from "./session.tsx";
import { AllowedStore } from "./allowed.tsx";
import { AuthGate } from "./auth-gate.tsx";
import { StaffInstall } from "./staff-install.tsx";
import { OfflineScreen } from "@fasolya/ui/components/AppStatus";
import { MoveScreen } from "./shop-pc-move.tsx";
import { UnsentScreen } from "./shop-pc-unsent.tsx";
import { UnreachableScreen } from "./shop-pc-emergency.tsx";
import { onShopPc } from "./local-address.ts";

import { APP_TYPE as BUSINESS_TYPE } from "../business-types/current.ts";

export function Providers({ children }: { children: ReactNode }) {
  const [services] = useState(createServices);   // once per app start
  // known only in the browser (the files are built without an address): false while prerendering, then the address's answer
  const shopPc = useSyncExternalStore(() => () => {}, onShopPc, () => false);
  // the service worker (public/sw.js): the installed app opens without internet, and push notifications are shown. While
  // developing it keeps no copies (?dev=1), so each change shows at once.
  useEffect(() => {
    if ("serviceWorker" in navigator) void navigator.serviceWorker.register(process.env.NODE_ENV === "production" ? "/sw.js" : "/sw.js?dev=1").catch(() => undefined);
  }, []);
  return (
    <LazyMotion features={domMax} strict>
      <ReduceMotionProvider>
        <AppearanceProvider list={themes[BUSINESS_TYPE]}>
          <LanguageProvider businessType={BUSINESS_TYPE} shopPc={shopPc}><ToastProvider><ServicesProvider services={services}><SessionProvider><AccountChoices /><AllowedStore><StaffInstall><AuthGate>{children}</AuthGate></StaffInstall></AllowedStore><UnsentScreen /></SessionProvider>
            <OfflineScreen /><MoveScreen /><UnreachableScreen /></ServicesProvider></ToastProvider></LanguageProvider>
        </AppearanceProvider>
      </ReduceMotionProvider>
    </LazyMotion>
  );
}
