"use client";
// apps/website/app/providers.tsx — what every fasolya.com page runs inside: Framer Motion loaded the light way
// (LazyMotion), the theme and the language (remembered in this browser: there is no account here), and "Reduce
// animations". No services: the website reads and writes nothing (CLAUDE.md section 1: no login, no database).
import type { ReactNode } from "react";
import { LazyMotion, domMax } from "motion/react";
import { AppearanceProvider } from "@fasolya/ui/appearance";
import { LanguageProvider } from "@fasolya/ui/language";
import { ReduceMotionProvider } from "@fasolya/ui/reduce-motion";
import themes from "../themes/index.ts";

export function Providers({ children }: { children: ReactNode }) {
  return (
    <LazyMotion features={domMax} strict>
      <ReduceMotionProvider>
        <AppearanceProvider list={themes}><LanguageProvider>{children}</LanguageProvider></AppearanceProvider>
      </ReduceMotionProvider>
    </LazyMotion>
  );
}
