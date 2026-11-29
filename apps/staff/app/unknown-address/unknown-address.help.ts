// apps/staff/app/unknown-address/unknown-address.help.ts — the help of the "Page not found" page and of its one button
// (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";

export const unknownAddressHelp: PageHelp = {
  page: "unknown-address",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2"],
  notes: [],
  buttons: [
    { id: "go-to-website", title: "website", summary: "help.website.summary", steps: ["help.website.step.1"] },
  ],
};
