// apps/customer/app/passkey-help.ts — the help of the "Is my face or fingerprint safe?" window (passkey-about.tsx), a shared
// window, so it keeps its own "?" (CLAUDE.md section 7, EVERY WINDOW EXPLAINS ITSELF). Its links are plain (OBVIOUS).
import type { PageHelp } from "@fasolya/ui/help";

export const passkeyWindows: { windows: Record<string, PageHelp> } = {
  windows: {
    about: { page: "passkey-about", title: "help.win_passkey.title", purpose: "help.win_passkey.purpose",
      steps: ["help.win_passkey.step.1"], notes: [], buttons: [] },
  },
};
