// apps/customer/app/login/login.help.ts — the help of the customer login page and of every button on it (CLAUDE.md
// section 7).
import type { PageHelp } from "@fasolya/ui/help";

export const loginHelp: PageHelp = {
  page: "login",
  title: "help.title",
  purpose: "help.purpose",
  steps: ["help.step.1", "help.step.2", "help.step.3"],
  notes: [],
  buttons: [
    // Face ID or a fingerprint (PASSKEY SIGN-UP RULE): one button signs in, or makes a new account with no email
    { id: "passkey-in", title: "passkey.sign_in", summary: "help.passkey_in.summary", steps: ["help.passkey_in.step.1", "help.passkey_in.step.2"],
      warnings: ["help.passkey_in.warning"] },
    { id: "send-code", title: "send_code", summary: "help.send_code.summary", steps: ["help.send_code.step.1"] },
    { id: "log-in", title: "log_in", summary: "help.log_in.summary", steps: ["help.log_in.step.1"], warnings: ["help.log_in.warning"] },
    { id: "resend", title: "resend", summary: "help.resend.summary", steps: ["help.resend.step.1"] },
    { id: "change-email", title: "change_email", summary: "help.change.summary", steps: ["help.change.step.1"] },
    { id: "start", title: "start", summary: "help.start.summary", steps: ["help.start.step.1", "help.start.step.2"] },
    { id: "have-account", title: "have_account", summary: "help.have_account.summary", steps: ["help.have_account.step.1"] },
  ],
};
