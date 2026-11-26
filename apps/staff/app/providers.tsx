"use client";
// apps/staff/app/providers.tsx — what every staff page runs inside: Framer Motion loaded the light way (LazyMotion,
// CLAUDE.md section 6), the user's theme from the business type's list, and the user's language.
import type { ReactNode } from "react";
import { LazyMotion, domAnimation } from "motion/react";
import { AppearanceProvider } from "@fasolya/ui/appearance";
import { LanguageProvider } from "@fasolya/ui/language";
import themes from "../themes/index.ts";

// shortcut: the business type is fixed to restaurant until the address decides it (restaurant.fasolya.com, … CLAUDE.md
// section 1); replace with the type read from the address and the login when the second type is built
const BUSINESS_TYPE = "restaurant";

export function Providers({ children }: { children: ReactNode }) {
  return (
    <LazyMotion features={domAnimation} strict>
      <AppearanceProvider list={themes[BUSINESS_TYPE]}>
        <LanguageProvider businessType={BUSINESS_TYPE}>{children}</LanguageProvider>
      </AppearanceProvider>
    </LazyMotion>
  );
}
