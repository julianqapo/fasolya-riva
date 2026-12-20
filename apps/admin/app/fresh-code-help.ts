// apps/admin/app/fresh-code-help.ts — the help of the "Confirm it's you" window (fresh-code.tsx), a shared window of the admin
// app, so it keeps its own "?" (CLAUDE.md section 7, EVERY WINDOW EXPLAINS ITSELF).
import type { PageHelp } from "@fasolya/ui/help";

export const freshWindows: { windows: Record<string, PageHelp> } = {
  windows: {
    code: { page: "fresh-code", title: "help.win_fresh.title", purpose: "help.win_fresh.purpose",
      steps: ["help.win_fresh.step.1", "help.win_fresh.step.2"], notes: [],
      buttons: [{ id: "fresh-confirm", title: "help.win_fresh.confirm", summary: "help.win_fresh.confirm.summary", steps: [] },
        { id: "fresh-resend", title: "help.win_fresh.resend", summary: "help.win_fresh.resend.summary", steps: [] }] },
  },
};
