// apps/customer/app/frame-help.ts — the help of the buttons the customer frame draws on every page (customer-shell.tsx,
// frame.tsx): the four tabs, Fasolya's name, Back, scan, the bell and its cards' buttons. Each page lists them with its own buttons, so its help explains every button
// on the screen (CLAUDE.md section 7).
import type { HelpEntry } from "@fasolya/ui/help";

export const frameHelp: HelpEntry[] = [
  { id: "tabs", title: "help.tabs.title", summary: "help.tabs.summary", steps: ["help.tabs.step.1"] },
  { id: "sidebar", title: "help.sidebar.title", summary: "help.sidebar.summary", steps: ["help.sidebar.step.1"] },
  { id: "brand", title: "help.brand.title", summary: "help.brand.summary", steps: ["help.brand.step.1"] },
  { id: "back", title: "back", summary: "help.back.summary", steps: ["help.back.step.1"] },
  { id: "scan", title: "help.scan.title", summary: "help.scan.summary", steps: ["help.scan.step.1"] },
  { id: "bell", title: "help.bell.title", summary: "help.bell.summary", steps: ["help.bell.step.1"] },
  { id: "alert", title: "help.alert.title", summary: "help.alert.summary", steps: ["help.alert.step.1"] },
];
