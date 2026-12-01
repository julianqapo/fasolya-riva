"use client";
// apps/staff/app/shop-pc-move.tsx — the move back to the cloud as staff see it on the shop PC (sql/RULES.md SYNC BARRIER,
// owner 2026-12-01: the progress and the time left on both sides, the shop PC and the cloud):
//   - while the PC still works and sends what waits: a slim line under the top bar with the bar, percentage and time left
//     (MoveNotice, in the staff shell);
//   - while the business is locked for the last changes: a screen over the app that says orders pause, with the same bar
//     (MoveScreen; every save would be refused meanwhile, SYNC_LOCKDOWN);
//   - once moved: a screen that sends staff to the cloud address, where they keep working (this PC takes no more orders);
//   - refused (the copies differ): nothing here; the business keeps working on the PC, the owner's card says it.
// It asks the PC itself (/setup/v1/status: shop-pc/server/src/lifecycle.ts) every 3 seconds during a move, every 15
// otherwise, and only on a shop PC's address (local-address.ts). One question for both parts (one shared poll).
import { useEffect, useState } from "react";
import { AnimatePresence, m } from "motion/react";
import { CloudUpload, ExternalLink, Lock, Power } from "lucide-react";
import { useServices } from "@fasolya/services/services";
import type { SetupStatus } from "@fasolya/services/shop-pc";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ProgressBar } from "@fasolya/ui/components/ProgressBar";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { useT, useLanguage } from "@fasolya/ui/language";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { formatNumber } from "@fasolya/ui/i18n";
import { duration, easing } from "@fasolya/ui/motion";
import { APP_TYPE } from "../business-types/current.ts";
import { onShopPc } from "./local-address.ts";
import styles from "./shop-pc-move.module.css";

let shared: SetupStatus | null = null, fails = 0;
const listeners = new Set<(s: SetupStatus | null) => void>();
const failListeners = new Set<(n: number) => void>();
/** Emergency mode: the PC's announced name and address, kept while it answers, for the day its normal name cannot be
 *  found (shop-pc-emergency.tsx). Why kept: then the PC cannot be asked any more. */
export const EMERGENCY_LINK = "fasolya:emergency-link";
let timer: ReturnType<typeof setTimeout> | null = null;

/** The PC's own status (/setup/v1/status), one poll for every part that shows it (the move here, the list of changes never
 *  sent in shop-pc-unsent.tsx): started by the first one shown, stopped when none is left. Null off a shop PC. */
export function useShopPcStatus(): SetupStatus | null {
  const { shopPc } = useServices().db;
  const [status, setStatus] = useState<SetupStatus | null>(shared);
  useEffect(() => {
    if (!onShopPc()) return;
    listeners.add(setStatus);
    const ask = async () => {
      try {
        shared = await shopPc.setupStatus(); listeners.forEach((l) => l(shared));
        fails = 0;
        if (shared.emergency && window.location.protocol === "https:") localStorage.setItem(EMERGENCY_LINK, JSON.stringify({ name: shared.emergency.name, address: shared.emergency.address }));
      } catch { fails++; }   // the PC cannot be reached: shop-pc-emergency.tsx says so
      failListeners.forEach((l) => l(fails));
      if (listeners.size) timer = setTimeout(ask, shared?.move && shared.move.stage !== "refused" ? 3_000 : 15_000);
    };
    if (!timer) void ask();
    return () => { listeners.delete(setStatus); if (!listeners.size && timer) { clearTimeout(timer); timer = null; } };
  }, [shopPc]);
  return status;
}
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
  const show = move?.stage === "locked" || move?.stage === "moved";
  const cloud = `${APP_TYPE}.fasolya.com`;
  return (
    <AnimatePresence>
      {show && (
        <m.div key={move.stage} className={styles.veil} role="alertdialog" aria-labelledby="move-title" {...fade}>
          <div className={styles.card}>
            <span className={styles.icon}><Icon icon={move.stage === "moved" ? Power : CloudUpload} size={30} /></span>
            {move.stage === "locked" ? <>
              <b id="move-title" className={styles.title}>{t("move.locked.title")}</b>
              <p className={styles.line}><Icon icon={Lock} size={17} />{t("move.locked.line")}</p>
              <div className={styles.full}><ProgressBar label={t("move.locked.title")} done={move.sent} total={move.total}
                detail={t("move.of", { done: formatNumber(move.sent, language), total: formatNumber(move.total, language) })} /></div>
              <p className={`${styles.line} ${styles.hl}`}><Icon icon={Power} size={17} />{t("move.keep_on")}</p>
            </> : <>
              <b id="move-title" className={styles.title}>{t("move.moved.title")}</b>
              <p className={styles.line}><Icon icon={Power} size={17} />{t("move.moved.line")}</p>
              <Button variant="primary" touch={touch} data-help="move-open-cloud" onClick={() => { window.location.href = `https://${cloud}/`; }}>
                <Icon icon={ExternalLink} size={16} />{t("move.moved.open", { address: cloud })}</Button>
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
