// apps/website/app/restaurant/restaurant.logic.ts — fasolya.com for restaurants: which part of the page is shown (Home,
// Features, Apps, Price), which group of features and which feature is open, and the theme-and-language window. The
// website reads and writes nothing (CLAUDE.md section 1: no login, no database); everything it says is in its i18n
// files, and its two links go to the apps themselves. No JSX, no styles.
"use client";
import { useState } from "react";

/** The two apps a restaurant uses (CLAUDE.md section 1, Web addresses). */
export const LINKS = {
  staff: "https://restaurant.fasolya.com",   // the owner and staff: sign up, menu, orders, kitchen, stock
  customer: "https://go.fasolya.com",        // the restaurant's customers: order, follow the order, chat, gifts
} as const;

export const SECTIONS = ["home", "features", "apps", "price"] as const;
export type Section = (typeof SECTIONS)[number];

/** Every feature, in four groups of at most five, so each group's list fits a phone without scrolling (STRICT SCREEN
 *  RULES 15); each feature has `feature.<id>.title`, `.line`, `.1`–`.3` and `.note`, each group `group.<id>`, in the
 *  i18n files. Only what the app really does is listed (each is in sql/RULES.md or a staff page), except "supply",
 *  shown as available by the owner's decision (2026-11-28) though not built yet (future-features.md). */
export const FEATURE_GROUPS = {
  run: ["kitchen", "offline", "bookings", "staff", "languages"],
  money: ["profit", "currency", "suppliers", "debts", "reports"],
  grow: ["online", "table", "meet", "gift", "supply"],
  safe: ["backup", "history", "remote"],
} as const;
export type Group = keyof typeof FEATURE_GROUPS;
export const GROUPS = Object.keys(FEATURE_GROUPS) as Group[];
export type Feature = (typeof FEATURE_GROUPS)[Group][number];
export const FEATURES: Feature[] = GROUPS.flatMap((g) => [...FEATURE_GROUPS[g]]);

/** What the free version on the shop computer has, and what the subscription adds (SUBSCRIPTION RULE: the local version
 *  is free and always works fully; the cloud is what is paid for). Keys `price.free.<n>` and `price.paid.<n>`. */
export const FREE_LINES = 4;
export const PAID_LINES = 7;

export function useRestaurantPage() {
  const [section, setSection] = useState<Section>("home");
  const [group, setGroup] = useState<Group>(GROUPS[0]);
  const [feature, setFeature] = useState<Feature>(FEATURE_GROUPS[GROUPS[0]][0]);
  const [featureOpen, setFeatureOpen] = useState(false);   // the phone opens a feature in a sheet
  const [choicesOpen, setChoicesOpen] = useState(false);
  return {
    section, group, feature, featureOpen, choicesOpen,
    show: (s: Section) => setSection(s),
    showGroup: (g: Group) => { setGroup(g); setFeature(FEATURE_GROUPS[g][0]); },   // a new group opens its first feature
    pick: (f: Feature) => { setFeature(f); setFeatureOpen(true); },
    closeFeature: () => setFeatureOpen(false),
    openChoices: () => setChoicesOpen(true),
    closeChoices: () => setChoicesOpen(false),
  };
}
export type PageState = ReturnType<typeof useRestaurantPage>;
