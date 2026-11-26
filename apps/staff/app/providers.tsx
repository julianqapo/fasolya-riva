"use client";
// apps/staff/app/providers.tsx — what every staff page runs inside: Framer Motion loaded the light way (LazyMotion,
// CLAUDE.md section 6; domMax because lists and the navigation move rows with layout animations), the user's theme
// from the business type's list, the user's language, "Reduce animations", the toasts, the services
// (services.container.ts), who is signed in (session.tsx), and the guard that shows nothing but the login page to a
// device that is not signed in (auth-gate.tsx).
import { useState, type ReactNode } from "react";
import { LazyMotion, domMax } from "motion/react";
import { AppearanceProvider } from "@fasolya/ui/appearance";
import { LanguageProvider } from "@fasolya/ui/language";
import { ReduceMotionProvider } from "@fasolya/ui/reduce-motion";
import { ToastProvider } from "@fasolya/ui/components/Toast";
import { ServicesProvider } from "@fasolya/services/services";
import themes from "../themes/index.ts";
import { createServices } from "../services.container.ts";
import { SessionProvider } from "./session.tsx";
import { AuthGate } from "./auth-gate.tsx";

import { APP_TYPE as BUSINESS_TYPE } from "../business-types/current.ts";

export function Providers({ children }: { children: ReactNode }) {
  const [services] = useState(createServices);   // once per app start
  return (
    <LazyMotion features={domMax} strict>
      <ReduceMotionProvider>
        <AppearanceProvider list={themes[BUSINESS_TYPE]}>
          <LanguageProvider businessType={BUSINESS_TYPE}><ToastProvider><ServicesProvider services={services}><SessionProvider><AuthGate>{children}</AuthGate></SessionProvider></ServicesProvider></ToastProvider></LanguageProvider>
        </AppearanceProvider>
      </ReduceMotionProvider>
    </LazyMotion>
  );
}
