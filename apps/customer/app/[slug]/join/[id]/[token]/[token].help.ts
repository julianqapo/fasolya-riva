// apps/customer/app/[slug]/join/[id]/[token]/[token].help.ts — the help of the page a table's QR code opens (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";
import { frameHelp } from "../../../../frame-help.ts";

export const joinHelp: PageHelp = {
  page: "join",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1"],
  notes: [],
  buttons: [
    { id: "retry", title: "try_again", summary: "help.retry.summary", steps: ["help.retry.step.1"] },
    { id: "to-place", title: "to_menu", summary: "help.to_place.summary", steps: ["help.to_place.step.1"] },
    ...frameHelp,
  ],
};
