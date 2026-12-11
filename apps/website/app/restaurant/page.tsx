"use client";
// apps/website/app/restaurant/page.tsx — fasolya.com for restaurants (fasolya.com/restaurant/, and fasolya.com itself
// while restaurants are the only type): what Fasolya does, its features, its two apps with their links, and the price.
// Entry only: picks the view for the screen and wires the logic to it.
import { useEffect } from "react";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useRestaurantPage } from "./restaurant.logic.ts";
import { RestaurantDesktop } from "./restaurant.view.desktop.tsx";
import { RestaurantTablet } from "./restaurant.view.tablet.tsx";
import { RestaurantPhone } from "./restaurant.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function RestaurantPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useRestaurantPage();
  // the browser tab in the visitor's language too; the server's Arabic title stays for Google and shared links (2026-12-11:
  // an English page sat under an Arabic tab)
  useEffect(() => { document.title = `Fasolya — ${t("hero.title")}`; }, [t]);
  const props = { t, rtl: LANGUAGES[language].dir === "rtl", lang: language, s };
  return layout === "phone" ? <RestaurantPhone {...props} /> : layout === "tablet" ? <RestaurantTablet {...props} /> : <RestaurantDesktop {...props} />;
}
