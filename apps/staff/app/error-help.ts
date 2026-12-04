// apps/staff/app/error-help.ts — the help of the two pages shown in place of the one asked for: a page that crashed
// (error.tsx), and a sign-in that could not be checked (not-checked.tsx). What happened, their buttons, and the side menu's
// own (CLAUDE.md section 7: every button on the screen is explained).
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

export const notCheckedHelp: PageHelp = {
  page: "not-checked",
  title: "signin_check.title",
  purpose: "help.signin_check.purpose",
  steps: ["help.signin_check.step.1", "help.signin_check.step.2"],
  notes: [],
  buttons: [
    { id: "signin-retry", title: "try_again", summary: "help.signin_check_retry.summary", steps: ["help.signin_check.step.2"] },
    { id: "signin-again", title: "move.moved.login", summary: "help.signin_check_login.summary", steps: ["help.signin_check_login.step.1"],
      warnings: ["help.signin_check_login.warning"] },
    installHelp,
    sidebarHelp,
    signOutHelp,
  ],
};
