"use client";
// apps/customer/app/providers.tsx — what every customer page runs inside: Framer Motion loaded the light way
// (LazyMotion, domMax for layout animations), the theme and language (saved on the account once signed in:
// session.tsx), animations that follow the device's reduce motion setting, the toasts, the customer services (services.container.ts), who is signed in, and the
// install state with its one install window (shared InstallGuide, the customer's own words). It also starts the service
// worker (public/sw.js), which shows push notifications (CLAUDE.md section 8).
import { useEffect, useState, type ReactNode } from "react";
import { LazyMotion, domMax } from "motion/react";
import { AppearanceProvider } from "@fasolya/ui/appearance";
import { LanguageProvider } from "@fasolya/ui/language";
import { ReduceMotionProvider } from "@fasolya/ui/reduce-motion";
import { ToastProvider } from "@fasolya/ui/components/Toast";
import { InstallWindow } from "@fasolya/ui/components/InstallGuide";
import { InstallProvider } from "@fasolya/ui/install-state";
import { CustomerServicesProvider } from "@fasolya/services/customer-services";
import themes from "../themes/index.ts";
import { createServices } from "../services.container.ts";
import { AccountTheme, SessionProvider, useSaveChoices } from "./session.tsx";
import { useSyncCustomerPush } from "./customer-push.ts";

export function Providers({ children }: { children: ReactNode }) {
  const [services] = useState(createServices);   // once per app start
  // while developing it keeps no copies (?dev=1), so each change shows at once
  useEffect(() => {
    if ("serviceWorker" in navigator) void navigator.serviceWorker.register(process.env.NODE_ENV === "production" ? "/sw.js" : "/sw.js?dev=1").catch(() => undefined);
  }, []);
  return (
    <LazyMotion features={domMax} strict>
      <ReduceMotionProvider>
        <CustomerServicesProvider services={services}>
          <SessionProvider>
            <Choices><ToastProvider><InstallProvider appName="Fasolya" audience="customer">{children}<InstallWindow /></InstallProvider></ToastProvider></Choices>
          </SessionProvider>
        </CustomerServicesProvider>
      </ReduceMotionProvider>
    </LazyMotion>
  );
}

function CustomerPushSync() {
  useSyncCustomerPush();
  return null;
}

/** Theme and language: remembered on the device, and on the account once signed in (CHOICES EVERYWHERE, REMEMBERED). */
function Choices({ children }: { children: ReactNode }) {
  const save = useSaveChoices();
  return (
    <AppearanceProvider list={themes} onChoose={save.theme}>
      <LanguageProvider onChoose={save.language}><AccountTheme /><CustomerPushSync />{children}</LanguageProvider>
    </AppearanceProvider>
  );
}
