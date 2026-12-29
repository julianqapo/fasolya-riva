"use client";
// apps/staff/app/shop-pc-move.tsx — the move back to the cloud as staff see it on the shop PC (sql/RULES.md SYNC BARRIER,
// owner 2026-12-01: the progress and the time left on both sides, the shop PC and the cloud):
//   - while the PC still works and sends what waits: a slim line under the top bar with the bar, percentage and time left
//     (MoveNotice, in the staff shell);
//   - while the business is locked for the last changes: a screen over the app that says orders pause, with the same bar
//     (MoveScreen; every save would be refused meanwhile, SYNC_LOCKDOWN);
//   - once moved: on a tablet that saw the move, a card that says why it logs in again; they go on at the same address, since
//     the PC now passes everything on to the cloud and prints from it (shop-pc/server/src/start/lifecycle.ts: cloud mode);
//   - refused (the copies differ): nothing here; the business keeps working on the PC, the owner's card says it.
// It asks the PC itself (/setup/v1/status: shop-pc/server/src/start/lifecycle.ts) every 3 seconds during a move or after a miss,
// every 15 otherwise, at once when a request got no answer, and only on a shop PC's address (local-address.ts), with the staff login when there is one. One question for both parts (one shared poll).
import { useEffect, useState } from "react";
import { AnimatePresence, m } from "motion/react";
import { CircleCheck, CloudUpload, Lock, LogIn, Power } from "lucide-react";
import { useServices } from "@fasolya/services/services";
import { errorCode, onNoAnswer } from "@fasolya/services/errors";
import type { SetupStatus } from "@fasolya/services/shop-pc";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ProgressBar } from "@fasolya/ui/components/ProgressBar";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { useT, useLanguage } from "@fasolya/ui/language";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { formatNumber } from "@fasolya/ui/i18n";
import { duration, easing } from "@fasolya/ui/motion";
import { onShopPc, shopPcAnswered } from "./local-address.ts";
import { nextLookMs } from "./shop-pc-look.ts";
import { useSession } from "./session.tsx";
import styles from "./shop-pc-move.module.css";

let shared: SetupStatus | null = null, fails = 0;
/** This tablet saw the move under way, so it is told when it is done. The PC says "moved" from then on; a tablet opened later
 *  just logs in. */
let sawMove = false;
const listeners = new Set<(s: SetupStatus | null) => void>();
const failListeners = new Set<(n: number) => void>();
/** Emergency mode: the PC's announced name and address, kept while it answers, for the day its normal name cannot be
 *  found (shop-pc-emergency.tsx). Why kept: then the PC cannot be asked any more. */
export const EMERGENCY_LINK = "fasolya:emergency-link";
let timer: ReturnType<typeof setTimeout> | null = null, asking = false, askNow: (() => void) | null = null;
const backListeners = new Set<() => void>();
/** Hears the shop PC answer again after it missed (an update restarted it, it was off); returns the way to stop. Pages read
 *  again then (on-return.ts), so nothing they show is from before the gap. */
export function onShopPcBack(listener: () => void): () => void {
  backListeners.add(listener);
  return () => { backListeners.delete(listener); };
}

/** The PC's own status (/setup/v1/status), one poll for every part that shows it (the move here, the list of changes never
 *  sent in shop-pc-unsent.tsx, the "cannot be reached" screen): started by the first one shown, stopped when none is left.
 *  How soon: shop-pc-look.ts (every 3 seconds once it missed); and at once when any request of this tablet got no answer
 *  (onNoAnswer). Null off a shop PC. */
export function useShopPcStatus(): SetupStatus | null {
  const { shopPc } = useServices().db;
  const [status, setStatus] = useState<SetupStatus | null>(shared);
  useEffect(() => {
    if (!onShopPc()) return;
    listeners.add(setStatus);
    const ask = async () => {
      if (asking) return;
      asking = true;
      if (timer) { clearTimeout(timer); timer = null; }
      const before = fails;
      try {
        shared = await shopPc.setupStatus(); if (underWay(shared)) sawMove = true; listeners.forEach((l) => l(shared));
        fails = 0;
        if (window.location.protocol === "https:") {
          try {
            if (shared.emergency) localStorage.setItem(EMERGENCY_LINK, JSON.stringify({ name: shared.emergency.name, address: shared.emergency.address }));
            else localStorage.removeItem(EMERGENCY_LINK);
          } catch { /* private mode or full storage never counts as the shop PC failing to answer */ }
        }
      } catch (e) {
        // not logged in yet, the PC itself has no internet, or its database restarts: the PC answered, so this is not "server offline"
        // (shopPcAnswered). A real miss (no answer) counts.
        if (shopPcAnswered(errorCode(e))) fails = 0; else fails++;
      }
      asking = false;
      failListeners.forEach((l) => l(fails));
      if (before > 0 && fails === 0) backListeners.forEach((l) => { try { l(); } catch { /* a page's own problem */ } });
      if (listeners.size) timer = setTimeout(ask, nextLookMs(underWay(shared), fails));
    };
    askNow = () => void ask();
    if (!timer && !asking) void ask();
    return () => {
      listeners.delete(setStatus);
      if (!listeners.size) { if (timer) clearTimeout(timer); timer = null; askNow = null; }
    };
  }, [shopPc]);
  return status;
}
// a tap that got no answer: ask the PC now (once per moment: a look already on its way answers for it)
if (typeof window !== "undefined") onNoAnswer(() => { if (onShopPc() && !asking) askNow?.(); });
const underWay = (s: SetupStatus | null) => s?.move?.stage === "moving" || s?.move?.stage === "locked";
const useMove = () => useShopPcStatus()?.move ?? null;

/** How many asks in a row the PC did not answer (0 while it answers); follows the same poll. */
export function useShopPcFails(): number {
  const [n, setN] = useState(fails);
  useEffect(() => { failListeners.add(setN); return () => { failListeners.delete(setN); }; }, []);
  useShopPcStatus();
  return n;
}

const fade = { initial: { opacity: 0 }, animate: { opacity: 1, transition: { duration: duration.base / 1000, ease: easing.out } },
  exit: { opacity: 0, transition: { duration: duration.fast / 1000, ease: easing.in } } };

/** Over the whole app while the business is locked for the move, and once it moved. */
export function MoveScreen() {
  const t = useT();
  const { language } = useLanguage();
  const move = useMove();
  const touch = useLayoutClass() !== "desktop";
  const { signOut } = useSession();
  const [told, setTold] = useState(false);
  // a later move on the same tab must be allowed to show its finished screen again
  useEffect(() => { if (move?.stage === "moving" || move?.stage === "locked") setTold(false); }, [move?.stage]);
  const show = move?.stage === "locked" || (move?.stage === "moved" && sawMove && !told);
  return (
    <AnimatePresence>
      {show && (
        <m.div key={move.stage} className={styles.veil} role="alertdialog" aria-labelledby="move-title" {...fade}>
          <div className={styles.card}>
            <span className={styles.icon}><Icon icon={move.stage === "moved" ? CircleCheck : CloudUpload} size={30} /></span>
            {move.stage === "locked" ? <>
              <b id="move-title" className={styles.title}>{t("move.locked.title")}</b>
              <p className={styles.line}><Icon icon={Lock} size={17} />{t("move.locked.line")}</p>
              <div className={styles.full}><ProgressBar label={t("move.locked.title")} done={move.sent} total={move.total}
                detail={t("move.of", { done: formatNumber(move.sent, language), total: formatNumber(move.total, language) })} /></div>
              <p className={`${styles.line} ${styles.hl}`}><Icon icon={Power} size={17} />{t("move.keep_on")}</p>
            </> : <>
              <b id="move-title" className={styles.title}>{t("move.moved.title")}</b>
              <p className={styles.line}><Icon icon={LogIn} size={17} flip />{t("move.moved.line")}</p>
              <Button variant="primary" touch={touch} data-help="move-log-in" onClick={() => { setTold(true); sawMove = false; return signOut().catch(() => undefined); }}>
                <Icon icon={LogIn} size={16} flip />{t("move.moved.login")}</Button>
            </>}
          </div>
        </m.div>
      )}
    </AnimatePresence>
  );
}

/** A slim line under the top bar while the PC still works and sends what waits before the lock. */
export function MoveNotice() {
  const t = useT();
  const { language } = useLanguage();
  const move = useMove();
  const on = move?.stage === "moving";
  return (
    <Reveal show={on}>
      <div className={styles.notice} role="status">
        <span className={styles.noticeIcon}><Icon icon={CloudUpload} size={18} /></span>
        <div className={styles.noticeText}>
          <b>{t("move.moving.title")}</b>
          {on && <ProgressBar label={t("move.moving.title")} done={move.sent} total={move.total}
            detail={t("move.of", { done: formatNumber(move.sent, language), total: formatNumber(move.total, language) })} />}
        </div>
      </div>
    </Reveal>
  );
}
