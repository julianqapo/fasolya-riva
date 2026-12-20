"use client";
// apps/website/app/providers.tsx — what every fasolya.com page runs inside: Framer Motion loaded the light way
// (LazyMotion), the theme and the language (remembered in this browser: there is no account here), and "Reduce
// animations". No services: the website reads and writes nothing but the public release list (CLAUDE.md section 1: no login, no
// database; the Download window, restaurant/download.ts).
// The language is the one the address names (site.ts); choosing another remembers it and opens its address.
import type { ReactNode } from "react";
import { LazyMotion, domMax } from "motion/react";
import { AppearanceProvider } from "@fasolya/ui/appearance";
import { LanguageProvider } from "@fasolya/ui/language";
import { ReduceMotionProvider } from "@fasolya/ui/reduce-motion";
import type { Language } from "@fasolya/ui/i18n";
import themes from "../themes/index.ts";
import { pathFor } from "./site.ts";

export function Providers({ lang, children }: { lang: Language; children: ReactNode }) {
  return (
    <LazyMotion features={domMax} strict>
      <ReduceMotionProvider>
        <AppearanceProvider list={themes}><LanguageProvider fixed={lang} onChoose={(l) => location.assign(pathFor(l))}>{children}</LanguageProvider></AppearanceProvider>
      </ReduceMotionProvider>
    </LazyMotion>
  );
}
