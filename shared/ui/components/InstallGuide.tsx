"use client";
// shared/ui/components/InstallGuide.tsx — installing the app, for both apps (CLAUDE.md section 6, Install guide), as
// designed in parked/apple-design/studio.html (owner, 2026-11-27): the install window (one tap where the browser has its
// own install window, otherwise the short steps for this exact browser) and the small banner on signed-in pages, a slim
// line under the top bar ("Not now" hides it for 30 days; the menu item stays). Built once here, never per page or per app.
import { useState } from "react";
import { BellRing, Copy, Download, EllipsisVertical, Share, SquarePlus, type LucideIcon } from "lucide-react";
import { AppLogo } from "./AppLogo.tsx";
import { Button } from "./Button.tsx";
import { Icon } from "./Icon.tsx";
import { Modal } from "./Modal.tsx";
import { shellWindows } from "../help.ts";
import { useInstall } from "../install-state.tsx";
import { useT } from "../language.tsx";
import { useLayoutClass } from "../useLayoutClass.ts";
import { Reveal } from "./Reveal.tsx";
import styles from "./InstallGuide.module.css";

type Step = { icon?: LucideIcon; text: string };

/** The app's icon: the shared AppLogo, the same file the browser tab shows. */
function AppIcon({ small = false }: { small?: boolean }) {
  return <span className={small ? `${styles.appIcon} ${styles.small}` : styles.appIcon}><AppLogo /></span>;
}

/** The install window: the browser decides which of the cases it shows (install.ts). */
export function InstallWindow() {
  const s = useInstall();
  const t = useT();
  const touch = useLayoutClass() !== "desktop";
  const [copied, setCopied] = useState(false);
  if (!s) return null;
  const k = s.kind;
  const steps: Step[] = k === "ios-safari" || k === "ios-other"
    ? [{ icon: Share, text: t(k === "ios-safari" ? "install.ios.1" : "install.ios_other.1") }, { icon: SquarePlus, text: t("install.ios.2") }, { text: t("install.ios.3") }]
    : k === "mac-safari" ? [{ text: t("install.mac.1") }, { text: t("install.mac.2") }]
    : k === "firefox-android" ? [{ icon: EllipsisVertical, text: t("install.ff_android.1") }, { text: t("install.ff_android.2") }]
    : k === "in-app" ? [{ icon: EllipsisVertical, text: t("install.in_app.1") }, { text: t("install.in_app.2") }]
    : [];
  // the browsers that cannot install here say where to go instead, with the link to copy
  const elsewhere = k === "in-app" || k === "mac-old" || k === "firefox-desktop" || k === "other";
  const lead = k === "in-app" ? t("install.in_app.title") : elsewhere ? t(`install.go.${k}`) : s.appName;
  const sub = k === "in-app" ? t("install.in_app.sub") : k === "prompt" ? t("install.app_line") : elsewhere ? t("install.go.sub")
    : t(`install.sub.${k}`);
  const copy = async () => {
    try { await navigator.clipboard.writeText(location.href); setCopied(true); setTimeout(() => setCopied(false), 2000); } catch { /* the address bar still has it */ }
  };
  const footer = k === "prompt"
    ? <Button variant="primary" touch={touch} data-help="obvious" onClick={() => void s.install()}>{t("install.button")}</Button>
    : elsewhere
      ? <Button touch={touch} data-help="obvious" onClick={() => void copy()}><Icon icon={Copy} size={16} />{t(copied ? "install.copied" : "install.copy")}</Button>
      : <Button variant="primary" touch={touch} data-help="obvious" onClick={s.close}>{t("install.done")}</Button>;
  return (
    <Modal open={s.isOpen} onClose={s.close} title={t("install.title")} icon={Download} context={t("install.context")} closeLabel={t("close")} help={{ of: shellWindows.windows.install, t }}
      origin={s.from} footer={<div className={styles.footer}>{footer}</div>}>
      <div className={styles.body}>
        {s.note && <p className={styles.note}>{s.note}</p>}
        <div className={styles.appCard}><AppIcon /><div><b className={styles.lead}>{lead}</b><span className={styles.sub}>{sub}</span></div></div>
        {steps.length > 0 && (
          <ol className={styles.steps}>
            {steps.map((x, i) => <li key={i}><span className={styles.num}>{i + 1}</span>{x.icon && <Icon icon={x.icon} size={17} />}<span>{x.text}</span></li>)}
          </ol>
        )}
        {k === "ios-other" && <p className={styles.line}>{t("install.ios_other.old")}</p>}
        {(k === "prompt" || k.startsWith("ios")) && (
          <p className={`${styles.line} ${k.startsWith("ios") ? styles.hl : ""}`}><Icon icon={BellRing} size={17} />
            {t(k === "prompt" ? (s.audience === "customer" ? "push.customer_line" : "install.alerts") : "install.ios.after")}</p>
        )}
      </div>
    </Modal>
  );
}

/** The small banner: a slim line under the top bar until the app is installed or "Not now" is tapped. It pushes the page
 *  down a little instead of floating over it, so it never covers a button (STRICT SCREEN RULES 14). */
// `when`: the app's own moment to offer it (the customer app: after the customer first opened a place; CLAUDE.md
// section 6, Install guide), never on the first screen someone lands on
export function InstallBanner({ when = true }: { when?: boolean } = {}) {
  const s = useInstall();
  const t = useT();
  const touch = useLayoutClass() !== "desktop";
  return (
    <Reveal show={!!s?.bannerShown && when}>
      <div className={styles.banner} role="region" aria-label={t("install.banner.title")}>
        <AppIcon small />
        <div className={styles.bannerText}><b>{t("install.banner.title")}</b><span>{t(s?.audience === "customer" ? "install.banner.sub_customer" : "install.banner.sub")}</span></div>
        <Button touch={touch} data-help="install-not-now" onClick={() => s?.notNow()}>{t("install.not_now")}</Button>
        <Button variant="primary" touch={touch} data-help="install-open" onClick={(e) => s?.open(e.currentTarget.getBoundingClientRect())}>
          {t("install.button")}</Button>
      </div>
    </Reveal>
  );
}
