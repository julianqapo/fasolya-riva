"use client";
// shared/ui/components/AppStatus.tsx — the two things an app says about itself, for both apps, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27):
// - the offline strap (customer app): a thin line at the top of the page while there is no internet, gone when it returns;
// - the offline screen (staff app): when this device loses the internet, a card over the page says so; the page stays under it, so
//   nothing typed is lost, and the card leaves by itself when the internet returns (CLAUDE.md section 6 and 9: never the
//   browser's own error page, and no reload needed);
// - "New version ready" (a slim line under the top bar of signed-in pages): the app compares its own version with the address's /version.json when it opens, every 30
//   minutes and when it comes back to the front, and offers Refresh; it never refreshes by itself (CLAUDE.md section 2,
//   Releases and updates: a refresh in the middle of an order loses what the waiter typed).
import { useCallback, useEffect, useState } from "react";
import { AnimatePresence, m } from "motion/react";
import { List, RefreshCw, WifiOff } from "lucide-react";
import { Button } from "./Button.tsx";
import { Icon } from "./Icon.tsx";
import { Reveal } from "./Reveal.tsx";
import { useT } from "../language.tsx";
import { useLayoutClass } from "../useLayoutClass.ts";
import { duration, easing } from "../motion.ts";
import styles from "./AppStatus.module.css";

const fade = { initial: { opacity: 0 }, animate: { opacity: 1, transition: { duration: duration.base / 1000, ease: easing.out } },
  exit: { opacity: 0, transition: { duration: duration.fast / 1000, ease: easing.in } } };

/** Whether the device says it has a network; "Try again" asks the address itself. */
function useOnline() {
  const [online, setOnline] = useState(true);
  useEffect(() => {
    const on = () => setOnline(true), off = () => setOnline(false);
    setOnline(navigator.onLine);
    window.addEventListener("online", on); window.addEventListener("offline", off);
    return () => { window.removeEventListener("online", on); window.removeEventListener("offline", off); };
  }, []);
  const check = useCallback(async () => {
    // any answer from this address means the connection is back (an address may have no page at "/", the answer still came)
    try { await fetch("/", { method: "HEAD", cache: "no-store", signal: AbortSignal.timeout(5_000) }); setOnline(true); } catch { setOnline(false); }
  }, []);
  return { online, check };
}

/** The offline strap (owner, 2026-12-01: "no screen, a line that says there is no internet"): one thin line at the top
 *  of the page while the device has no internet; it slides in, the page moves down under it (nothing is covered), and it
 *  slides away by itself when the internet returns. Used by the customer app; the staff app keeps the offline card. */
export function OfflineStrap() {
  const t = useT();
  const { online } = useOnline();
  return (
    <Reveal show={!online}>
      <div className={styles.strap} role="status"><Icon icon={WifiOff} size={15} />{t("offline.strap")}</div>
    </Reveal>
  );
}

/** The offline card, over the whole screen while there is no connection. */
export function OfflineScreen() {
  const t = useT();
  const { online, check } = useOnline();
  const [busy, setBusy] = useState(false);
  const touch = useLayoutClass() !== "desktop";
  return (
    <AnimatePresence>
      {!online && (
        <m.div key="offline" className={styles.veil} role="alertdialog" aria-labelledby="offline-title" {...fade}>
          <m.div className={styles.card} initial={{ scale: 0.96 }} animate={{ scale: 1, transition: { duration: duration.base / 1000, ease: easing.out } }}>
            <span className={styles.icon}><Icon icon={WifiOff} size={30} /></span>
            <b id="offline-title" className={styles.title}>{t("offline.title")}</b>
            <p className={styles.line}><Icon icon={RefreshCw} size={17} />{t("offline.back")}</p>
            <p className={styles.line}><Icon icon={List} size={17} />{t("offline.kept")}</p>
            <p className={`${styles.line} ${styles.hl}`}><Icon icon={WifiOff} size={17} />{t("offline.check")}</p>
            <Button variant="primary" touch={touch} loading={busy} data-help="offline-retry"
              onClick={async () => { setBusy(true); await check(); setBusy(false); }}>{t("try_again")}</Button>
          </m.div>
        </m.div>
      )}
    </AnimatePresence>
  );
}

const EVERY = 30 * 60 * 1000;

/** "New version ready", a slim line under the top bar when the address serves a newer version than the one running. The
 *  version is this build's own (set when its files were built, NEXT_PUBLIC_APP_VERSION); without one (development)
 *  nothing is compared. */
export function NewVersionNotice() {
  const t = useT();
  const [newer, setNewer] = useState(false);
  const touch = useLayoutClass() !== "desktop";
  const version = process.env.NEXT_PUBLIC_APP_VERSION;
  useEffect(() => {
    if (!version) return;
    const look = async () => {
      try {
        const r = await fetch("/version.json", { cache: "no-store", signal: AbortSignal.timeout(10_000) });
        if (r.ok) setNewer(((await r.json()) as { version?: string }).version !== version);
      } catch { /* offline: the offline screen says so; asked again later */ }
    };
    void look();
    const id = setInterval(look, EVERY);
    const front = () => { if (document.visibilityState === "visible") void look(); };
    document.addEventListener("visibilitychange", front);
    return () => { clearInterval(id); document.removeEventListener("visibilitychange", front); };
  }, [version]);
  return (
    <Reveal show={newer}>
      <div className={styles.notice} role="status">
        <span className={styles.noticeIcon}><Icon icon={RefreshCw} size={18} /></span>
        <div className={styles.noticeText}><b>{t("update.title")}</b><span>{t("update.sub")}</span></div>
        <Button variant="primary" touch={touch} data-help="update-refresh" onClick={() => location.reload()}>{t("update.refresh")}</Button>
      </div>
    </Reveal>
  );
}
