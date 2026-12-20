// apps/customer/app/passkey-about.tsx — "Is my face or fingerprint safe?": one small link wherever the customer meets Face ID
// (the login's Face ID button, Account's Face ID and fingerprint window), and the window it opens, which says simply that
// Fasolya never gets or keeps a face or a fingerprint, with Apple's and Google's own pages (owner, 2026-12-20; PASSKEY
// SIGN-UP RULE). Why: a customer asked for their face by an app worries it is stored; one calm answer, drawn once (STRICT
// SCREEN RULES 28). Its words: the app dictionary app/i18n/ (frame.ts: withFrame). No data access.
import { useState } from "react";
import { ExternalLink, Fingerprint, KeyRound, LockKeyhole, ServerOff, ShieldCheck } from "lucide-react";
import { Icon } from "@fasolya/ui/components/Icon";
import { Modal } from "@fasolya/ui/components/Modal";
import type { T } from "./customer-shell.tsx";
import { passkeyWindows } from "./passkey-help.ts";
import ui from "./ui.module.css";

/** One fact per line, with its icon (STRICT SCREEN RULES 13). */
const FACTS = [
  [Fingerprint, "passkey_about.stays"],
  [ServerOff, "passkey_about.never"],
  [KeyRound, "passkey_about.key"],
  [LockKeyhole, "passkey_about.unlock"],
] as const;

/** Apple's and Google's own pages, each read on 2026-12-20: each says the face or finger, or the secret key, stays on the phone. */
const SOURCES = [
  ["passkey_about.apple_face", "https://support.apple.com/en-us/102381"],
  ["passkey_about.apple_passkey", "https://support.apple.com/en-us/102195"],
  ["passkey_about.google", "https://support.google.com/accounts/answer/13548313"],
] as const;

/** The link and its window. `inWindow`: opened from another window (Account's), so the window has Back to it (CLEAR HEADERS). */
export function PasskeyAbout({ t, context, inWindow = false }: { t: T; context: string; inWindow?: boolean }) {
  const [open, setOpen] = useState(false);
  const close = () => setOpen(false);
  return (
    <>
      <button type="button" className={ui.aboutLink} data-help="passkey-about" onClick={() => setOpen(true)}>
        <Icon icon={ShieldCheck} size={16} />{t("passkey_about.open")}</button>
      <Modal open={open} onClose={close} title={t("passkey_about.title")} icon={ShieldCheck} context={context} closeLabel={t("close")}
        back={inWindow ? { label: t("back"), onBack: close } : undefined} help={{ of: passkeyWindows.windows.about, t }}>
        <div className={ui.form}>
          <div className={ui.inset}>
            {FACTS.map(([icon, key]) => <div key={key} className={ui.row}><Icon icon={icon} size={18} /><span className={ui.grow}>{t(key)}</span></div>)}
          </div>
          <p className={`${ui.sub} ${ui.flush}`}>{t("passkey_about.read")}</p>
          <div className={ui.inset}>
            {SOURCES.map(([key, href]) => (
              <a key={key} className={ui.row} href={href} target="_blank" rel="noopener noreferrer" data-help="obvious">
                <span className={ui.grow}>{t(key)}</span><Icon icon={ExternalLink} size={16} /></a>
            ))}
          </div>
        </div>
      </Modal>
    </>
  );
}
