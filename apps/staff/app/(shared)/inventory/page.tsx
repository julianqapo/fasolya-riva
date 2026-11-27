"use client";
// apps/staff/app/(shared)/inventory/page.tsx — Inventory: the products kept in stock and what is left, each one's batches
// and losses; stock out (damaged, expired, used, returned), correct or delete a batch, cancel a loss, a batch made
// in-house (sql: product, product_finish, product_finish_movement; record_damage, record_write_off, record_consumption,
// record_return_to_supplier, cancel_movement, correct_batch, delete_unused_batch, receive_stock, read_costs). Entry only.
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { useLanguage, useT } from "@fasolya/ui/language";
import { LANGUAGES } from "@fasolya/ui/i18n";
import { useInventory } from "./inventory.logic.ts";
import { InventoryDesktop } from "./inventory.view.desktop.tsx";
import { InventoryTablet } from "./inventory.view.tablet.tsx";
import { InventoryPhone } from "./inventory.view.phone.tsx";
import en from "./i18n/en.json";
import ar from "./i18n/ar.json";
import syr from "./i18n/syr.json";
import ku from "./i18n/ku.json";

const WORDS = { en, ar, syr, ku };

export default function InventoryPage() {
  const layout = useLayoutClass();
  const { language } = useLanguage();
  const t = useT(WORDS);
  const s = useInventory(t, language, layout !== "phone");
  const props = { t, language, rtl: LANGUAGES[language].dir === "rtl", s };
  return layout === "phone" ? <InventoryPhone {...props} /> : layout === "tablet" ? <InventoryTablet {...props} /> : <InventoryDesktop {...props} />;
}
