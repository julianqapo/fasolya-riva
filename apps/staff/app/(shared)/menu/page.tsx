"use client";
// apps/staff/app/(shared)/menu/page.tsx — Menu: the business's sections (kitchen, drinks…) and products, with their
// names in the four languages, unit, kind (made in the kitchen or sold from stock), price, kitchen cost and "sold now"
// (sql: menu, product, product_price, product_prep; manage_menu). Every business type sells products, so it is a shared
// page; what a type calls it comes from business-types/<type>.ts. Entry only: picks the view and wires the logic to it.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useMenu } from "./menu.logic.ts";
import { MenuDesktop } from "./menu.view.desktop.tsx";
import { MenuTablet } from "./menu.view.tablet.tsx";
import { MenuPhone } from "./menu.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function MenuPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useMenu(t, language);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <MenuPhone {...props} /> : layout === "tablet" ? <MenuTablet {...props} /> : <MenuDesktop {...props} />;
}
