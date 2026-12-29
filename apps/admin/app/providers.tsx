"use client";
// apps/admin/app/providers.tsx — what every admin page runs inside: Framer Motion loaded the light way (LazyMotion), the
// theme and language (remembered on this device: an admin has no staff row to save them on), animations that follow the
// device's reduce motion setting, the toasts, the services (services.container.ts), who is signed in (session.tsx), the
// new-code step for changes (fresh-code.tsx), installing the app, the offline screen, and the guard that shows nothing but
// the login page to a device that is not signed in (gate.tsx).
import { useEffect, useState, type ReactNode } from "react";
import { LazyMotion, domMax } from "motion/react";
import { AppearanceProvider } from "@fasolya/ui/appearance";
import { LanguageProvider } from "@fasolya/ui/language";
import { ReduceMotionProvider } from "@fasolya/ui/reduce-motion";
import { ToastProvider } from "@fasolya/ui/components/Toast";
import { InstallProvider } from "@fasolya/ui/install-state";
import { OfflineScreen } from "@fasolya/ui/components/AppStatus";
import { AdminServicesProvider } from "@fasolya/services/admin-services";
import themes from "../themes/index.ts";
import { createServices } from "../services.container.ts";
import { SessionProvider } from "./session.tsx";
import { AdminPushProvider } from "./admin-push.ts";
import { FreshCodeProvider } from "./fresh-code.tsx";
import { Gate } from "./gate.tsx";

export function Providers({ children }: { children: ReactNode }) {
  const [services] = useState(createServices);   // once per app start
  // the service worker (public/sw.js) shows the alert sender's push notifications
  useEffect(() => { if ("serviceWorker" in navigator) void navigator.serviceWorker.register("/sw.js").catch(() => undefined); }, []);
  return (
    <LazyMotion features={domMax} strict>
      <ReduceMotionProvider>
        <AppearanceProvider list={themes}>
          <LanguageProvider><ToastProvider><AdminServicesProvider services={services}>
            <InstallProvider appName="Fasolya Admin"><SessionProvider><AdminPushProvider><FreshCodeProvider><Gate>{children}</Gate></FreshCodeProvider></AdminPushProvider></SessionProvider></InstallProvider>
            <OfflineScreen /></AdminServicesProvider></ToastProvider></LanguageProvider>
        </AppearanceProvider>
      </ReduceMotionProvider>
    </LazyMotion>
  );
}
