// apps/staff/app/login/login.help.ts — the help of the login page and of every button on it (CLAUDE.md section 7).
import type { PageHelp } from "@fasolya/ui/help";

export const loginHelp: PageHelp = {
  page: "login",
  title: "help.title",
  purpose: "help.purpose",
  canDo: ["help.can_do.1", "help.can_do.2"],
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  cannotDo: ["help.cannot_do.2"],
  buttons: [
    { id: "login-owner", title: "tab.owner", summary: "help.tab_owner.summary", steps: ["help.tab_owner.step.1"] },
    { id: "login-staff", title: "tab.staff", summary: "help.tab_staff.summary", steps: ["help.tab_staff.step.1"] },
    { id: "staff-log-in", title: "help.staff_log_in.title", summary: "help.staff_log_in.summary", steps: ["help.staff_log_in.step.1"],
      warnings: ["help.staff_log_in.warning"] },
    { id: "show-password", title: "show_password", summary: "help.show.summary", steps: ["help.show.step.1"] },
    { id: "create-business", title: "business.create", summary: "help.create.summary", steps: ["help.create.step.1", "help.create.step.2"],
      warnings: ["help.create.warning"] },
    { id: "currency-why", title: "why.title", summary: "help.why.summary", steps: ["help.why.step.1"] },
    { id: "leave-sign-up", title: "change_email", summary: "help.leave.summary", steps: ["help.leave.step.1"] },
    { id: "send-code", title: "send_code", summary: "help.send_code.summary", steps: ["help.send_code.step.1"] },
    { id: "log-in", title: "log_in", summary: "help.log_in.summary", steps: ["help.log_in.step.1"],
      warnings: ["help.log_in.warning"] },
    { id: "resend", title: "resend", summary: "help.resend.summary", steps: ["help.resend.step.1"] },
    { id: "change-email", title: "change_email", summary: "help.change.summary", steps: ["help.change.step.1"] },
  ],
};
