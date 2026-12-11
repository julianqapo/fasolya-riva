// apps/customer/app/[slug]/[slug].help.ts — the help of a place's page and of every button on it (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";
import { frameHelp } from "../frame-help.ts";
import { menuHelp } from "../menu-help.ts";

/** The page's own window: "Sign in to order", opened by a visitor's Add (owner, 2026-12-11), with its own "?". */
export const placeWindows: { windows: Record<string, PageHelp> } = {
  windows: {
    sign_in: { page: "sign_in", title: "help.win_sign_in.title", purpose: "help.win_sign_in.purpose", steps: ["help.win_sign_in.step.1"], notes: [],
      buttons: [{ id: "sign-in", title: "sign_in.go", summary: "help.sign_in.summary", steps: ["help.sign_in.step.1"] }] },
  },
};

export const placeHelp: PageHelp = {
  page: "place",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: [],
  buttons: [
    ...menuHelp,
    { id: "pin", title: "pin", summary: "help.pin.summary", steps: ["help.pin.step.1"] },
    { id: "seat", title: "help.seat.title", summary: "help.seat.summary", steps: ["help.seat.step.1"] },
    { id: "retry", title: "try_again", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    ...frameHelp,
  ],
  windows: placeWindows.windows,
};
