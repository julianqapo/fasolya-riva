// apps/customer/app/frame-help.ts — the help of the buttons the customer frame draws on every page (customer-shell.tsx):
// the four tabs, Fasolya's name, Back. Each page lists them with its own buttons, so its help explains every button
// on the screen (CLAUDE.md section 7).
import type { HelpEntry } from "@fasolya/ui/help";

export const frameHelp: HelpEntry[] = [
  { id: "tabs", title: "help.tabs.title", summary: "help.tabs.summary", steps: ["help.tabs.step.1"] },
  { id: "brand", title: "help.brand.title", summary: "help.brand.summary", steps: ["help.brand.step.1"] },
  { id: "back", title: "back", summary: "help.back.summary", steps: ["help.back.step.1"] },
];
