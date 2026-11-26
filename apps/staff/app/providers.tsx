"use client";
// apps/staff/app/providers.tsx — what every staff page runs inside: Framer Motion loaded the light way (LazyMotion,
// CLAUDE.md section 6; domMax because lists and the navigation move rows with layout animations), the user's theme
// from the business type's list, the user's language, "Reduce animations", the toasts, and the services
// (services.container.ts).
import { useState, type ReactNode } from "react";
import { LazyMotion, domMax } from "motion/react";
import { AppearanceProvider } from "@fasolya/ui/appearance";
import { LanguageProvider } from "@fasolya/ui/language";
import { ReduceMotionProvider } from "@fasolya/ui/reduce-motion";
import { ToastProvider } from "@fasolya/ui/components/Toast";
import { ServicesProvider } from "@fasolya/services/services";
import themes from "../themes/index.ts";
import { createServices } from "../services.container.ts";

// shortcut: the business type is fixed to restaurant until the address decides it (restaurant.fasolya.com, … CLAUDE.md
// section 1); replace with the type read from the address and the login when the second type is built
const BUSINESS_TYPE = "restaurant";

export function Providers({ children }: { children: ReactNode }) {
  const [services] = useState(createServices);   // once per app start
  return (
    <LazyMotion features={domMax} strict>
      <ReduceMotionProvider>
        <AppearanceProvider list={themes[BUSINESS_TYPE]}>
          <LanguageProvider businessType={BUSINESS_TYPE}><ToastProvider><ServicesProvider services={services}>{children}</ServicesProvider></ToastProvider></LanguageProvider>
        </AppearanceProvider>
      </ReduceMotionProvider>
    </LazyMotion>
  );
}
