"use client";
// apps/customer/app/providers.tsx — what every customer page runs inside: Framer Motion loaded the light way
// (LazyMotion, domMax for layout animations), the theme and language (saved on the account once signed in:
// session.tsx), "Reduce animations", the toasts, the customer services (services.container.ts) and who is signed in.
import { useState, type ReactNode } from "react";
import { LazyMotion, domMax } from "motion/react";
import { AppearanceProvider } from "@fasolya/ui/appearance";
import { LanguageProvider } from "@fasolya/ui/language";
import { ReduceMotionProvider } from "@fasolya/ui/reduce-motion";
import { ToastProvider } from "@fasolya/ui/components/Toast";
import { CustomerServicesProvider } from "@fasolya/services/customer-services";
import themes from "../themes/index.ts";
import { createServices } from "../services.container.ts";
import { AccountTheme, SessionProvider, useSaveChoices } from "./session.tsx";

export function Providers({ children }: { children: ReactNode }) {
  const [services] = useState(createServices);   // once per app start
  return (
    <LazyMotion features={domMax} strict>
      <ReduceMotionProvider>
        <CustomerServicesProvider services={services}>
          <SessionProvider>
            <Choices><ToastProvider>{children}</ToastProvider></Choices>
          </SessionProvider>
        </CustomerServicesProvider>
      </ReduceMotionProvider>
    </LazyMotion>
  );
}

/** Theme and language: remembered on the device, and on the account once signed in (CHOICES EVERYWHERE, REMEMBERED). */
function Choices({ children }: { children: ReactNode }) {
  const save = useSaveChoices();
  return (
    <AppearanceProvider list={themes} onChoose={save.theme}>
      <LanguageProvider onChoose={save.language}><AccountTheme />{children}</LanguageProvider>
    </AppearanceProvider>
  );
}
