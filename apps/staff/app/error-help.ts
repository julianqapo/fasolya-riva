// apps/staff/app/error-help.ts — the help of the page a crashed staff page is replaced by (error.tsx): what happened,
// Try again, and the side menu's own buttons (CLAUDE.md section 7: every button on the screen is explained).
import { installHelp, sidebarHelp, signOutHelp, type PageHelp } from "@fasolya/ui/help";

export const crashedHelp: PageHelp = {
  page: "crashed",
  title: "help.crashed.title",
  purpose: "help.crashed.purpose",
  steps: ["help.crashed.step.1", "help.crashed.step.2"],
  notes: [],
  buttons: [
    { id: "crashed-retry", title: "try_again", summary: "help.crashed_retry.summary", steps: ["help.crashed_retry.step.1"] },
    installHelp,
    sidebarHelp,
    signOutHelp,
  ],
};
