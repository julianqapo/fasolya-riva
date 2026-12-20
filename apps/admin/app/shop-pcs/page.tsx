"use client";
// apps/admin/app/shop-pcs/page.tsx — Shop PCs: every shop PC, the version it runs and how it is doing, so a silent or stuck
// shop is seen before its owner calls. Reads only. Entry only: picks the view for the screen.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useShopPcs } from "./shop-pcs.logic.ts";
import { ShopPcsDesktop } from "./shop-pcs.view.desktop.tsx";
import { ShopPcsTablet } from "./shop-pcs.view.tablet.tsx";
import { ShopPcsPhone } from "./shop-pcs.view.phone.tsx";
import { withApp } from "../words.ts";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = withApp({ en, ar, syr, ku });

export default function ShopPcsPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useShopPcs(t);
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <ShopPcsPhone {...props} /> : layout === "tablet" ? <ShopPcsTablet {...props} /> : <ShopPcsDesktop {...props} />;
}
