// apps/customer/app/frame-help.ts — the help of the buttons the customer frame draws on every page (customer-shell.tsx,
// frame.tsx): the four tabs, Fasolya's name, Install app (the large screen's sidebar), Back, scan, the bell and its cards' buttons. Each page lists them with its own buttons, so its help explains every button
// on the screen (CLAUDE.md section 7).
import type { HelpEntry, PageHelp } from "@fasolya/ui/help";

/** The frame's one window, the camera that scans a table's code (frame.tsx), with its own "?" (owner, 2026-12-08). */
export const frameWindows: { windows: Record<string, PageHelp> } = {
  windows: {
    scan: { page: "scan", title: "help.win_scan.title", purpose: "help.win_scan.purpose", steps: ["help.win_scan.step.1", "help.win_scan.step.2"], notes: [],
      buttons: [] },
  },
};

export const frameHelp: HelpEntry[] = [
  { id: "tabs", title: "help.tabs.title", summary: "help.tabs.summary", steps: ["help.tabs.step.1"] },
  { id: "sidebar", title: "help.sidebar.title", summary: "help.sidebar.summary", steps: ["help.sidebar.step.1"] },
  { id: "install", title: "install", summary: "help.install.summary", steps: ["help.install.step.1"] },
  { id: "brand", title: "help.brand.title", summary: "help.brand.summary", steps: ["help.brand.step.1"] },
  { id: "back", title: "back", summary: "help.back.summary", steps: ["help.back.step.1"] },
  { id: "scan", title: "help.scan.title", summary: "help.scan.summary", steps: ["help.scan.step.1"] },
  { id: "bell", title: "help.bell.title", summary: "help.bell.summary", steps: ["help.bell.step.1"] },
  { id: "alert", title: "help.alert.title", summary: "help.alert.summary", steps: ["help.alert.step.1"] },
  { id: "alert-phone", title: "help.alert_phone.title", summary: "help.alert_phone.summary", steps: ["help.alert_phone.step.1"] },
];

/** Orders, History and Account for a visitor who is not signed in (gate.tsx): the frame's buttons it draws, and Sign in. */
export const signedOutHelp: PageHelp = {
  page: "signed-out",
  title: "help.signed_out.title",
  purpose: "help.signed_out.purpose",
  steps: ["help.signed_out.step.1", "help.signed_out.step.2"],
  notes: [],
  buttons: [
    { id: "sign-in", title: "sign_in", summary: "help.sign_in.summary", steps: ["help.sign_in.step.1"] },
    ...frameHelp.filter((b) => ["tabs", "sidebar", "install", "brand"].includes(b.id)),
  ],
};

/** Any page whose sign-in could not be read (gate.tsx): the frame's buttons it draws, and Try again. */
export const notCheckedHelp: PageHelp = {
  page: "not-checked",
  title: "help.not_checked.title",
  purpose: "help.not_checked.purpose",
  steps: ["help.not_checked.step.1", "help.not_checked.step.2"],
  notes: [],
  buttons: [
    { id: "retry", title: "try_again", summary: "help.not_checked_retry.summary", steps: ["help.crashed_retry.step.1"] },
    ...frameHelp.filter((b) => ["tabs", "sidebar", "install", "brand"].includes(b.id)),
  ],
};

/** A page that stopped (error.tsx): the frame's buttons it draws, and Try again. */
export const crashedHelp: PageHelp = {
  page: "crashed",
  title: "help.crashed.title",
  purpose: "help.crashed.purpose",
  steps: ["help.crashed.step.1", "help.crashed.step.2"],
  notes: [],
  buttons: [
    { id: "crashed-retry", title: "try_again", summary: "help.crashed_retry.summary", steps: ["help.crashed_retry.step.1"] },
    ...frameHelp.filter((b) => ["tabs", "sidebar", "install", "brand"].includes(b.id)),
  ],
};
