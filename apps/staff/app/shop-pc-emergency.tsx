"use client";
// apps/staff/app/shop-pc-emergency.tsx — emergency mode in the staff app (CLAUDE.md section 2, Local address and HTTPS,
// step 5; hybrid only):
//   - UnreachableScreen: on a shop PC's address, when the PC stops answering (twice in a row, 3 seconds apart, or at once after
//     a tap that got no answer: shop-pc-move.tsx) while this device still has a network, a screen says so; on the normal https
//     address, if this device kept the PC's emergency link (its announced name and address, saved while it answered), it
//     offers "Internet is down: keep working here" and, under it, the plain address for a tablet that does not understand .local
//     names. Cloud businesses never have the link: without internet there is nothing to reach. On the emergency page itself it
//     says only that the PC is not answering (staff are already where the link leads). Why there too: a PC switched off during
//     an outage left the emergency page silent, every tap failing. It leaves by itself when the PC answers again.
//     In Fasolya's Android app (apps/staff-android) never the link: that app reaches the PC without internet, always encrypted, so when
//     it cannot, the emergency page could not either. "Another shop" is there instead: the app is for one shop at a time, and this
//     screen is all a waiter sees who now works elsewhere.
//   - EmergencyNotice: on the emergency page itself (plain http at the announced name or the address), a line under the top
//     bar: the business's name and "Emergency mode"; once the internet is back, "Finish what you're doing, then go back to
//     the app" (on iPhone and iPad: close this page and open Fasolya from the home screen).
import { AnimatePresence, m } from "motion/react";
import { useEffect, useState } from "react";
import { ExternalLink, ServerOff, TriangleAlert, Wifi } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { useT } from "@fasolya/ui/language";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { inAndroidApp } from "@fasolya/ui/install";
import { duration, easing } from "@fasolya/ui/motion";
import { onShopPc } from "./local-address.ts";
import { MISSES_SHOWN } from "./shop-pc-look.ts";
import { EMERGENCY_LINK, useShopPcFails, useShopPcStatus } from "./shop-pc-move.tsx";
import styles from "./shop-pc-emergency.module.css";

const fade = { initial: { opacity: 0 }, animate: { opacity: 1, transition: { duration: duration.base / 1000, ease: easing.out } },
  exit: { opacity: 0, transition: { duration: duration.fast / 1000, ease: easing.in } } };
const plain = () => typeof window !== "undefined" && window.location.protocol === "http:" && onShopPc();
const saved = (): { name: string; address: string | null } | null => {
  try { return JSON.parse(localStorage.getItem(EMERGENCY_LINK) ?? "null"); } catch { return null; }
};

/** Over the app when the shop PC stopped answering on its normal address. */
export function UnreachableScreen() {
  const t = useT();
  const touch = useLayoutClass() !== "desktop";
  const fails = useShopPcFails();
  const [online, setOnline] = useState(true);
  useEffect(() => { setOnline(navigator.onLine); const on = () => setOnline(true), off = () => setOnline(false);
    window.addEventListener("online", on); window.addEventListener("offline", off);
    return () => { window.removeEventListener("online", on); window.removeEventListener("offline", off); }; }, []);
  // on a shop PC's address; with no network at all, the offline screen speaks instead
  const show = fails >= MISSES_SHOWN && online && onShopPc();
  const here = plain();   // the emergency page: no link to itself
  const app = show && inAndroidApp();   // Fasolya's own Android app
  const link = show && !here && !app ? saved() : null;
  return (
    <AnimatePresence>
      {show && (
        <m.div key="unreachable" className={styles.veil} role="alertdialog" aria-labelledby="unreachable-title" {...fade}>
          <div className={styles.card}>
            <span className={styles.icon}><Icon icon={ServerOff} size={30} /></span>
            <b id="unreachable-title" className={styles.title}>{t("emergency.unreachable.title")}</b>
            <p className={styles.line}><Icon icon={Wifi} size={17} />{t(here ? "emergency.unreachable.plain" : "emergency.unreachable.line")}</p>
            {link ? <>
              <Button variant="primary" touch={touch} data-help="emergency-open" onClick={() => { window.location.href = `http://${link.name}/`; }}>
                <Icon icon={ExternalLink} size={16} flip />{t("emergency.keep_working")}</Button>
              {link.address && <p className={styles.small}>{t("emergency.or_address")} <a className={styles.link} href={`http://${link.address}/`}><bdi dir="ltr">http://{link.address}</bdi></a></p>}
            </> : <p className={styles.line}><Icon icon={TriangleAlert} size={17} />{t("emergency.check_pc")}</p>}
            {/* it asks again by itself (shop-pc-look.ts): said, so nobody reloads the page or restarts the tablet (2026-12-10) */}
            <p className={styles.small}>{t("emergency.retrying")}</p>
            {app && <Button touch={touch} data-help="obvious" onClick={() => { window.location.href = "fasolya-app://shop"; }}>{t("emergency.other_shop")}</Button>}
          </div>
        </m.div>
      )}
    </AnimatePresence>
  );
}

/** A line under the top bar on the emergency page: whose PC this is, and, once the internet is back, to go back. */
export function EmergencyNotice({ business }: { business: string }) {
  const t = useT();
  const status = useShopPcStatus();
  // a plain page of a PC that has an emergency door (never the plain development address, which has none)
  const on = plain() && !!status?.emergency;
  const back = status?.emergency?.state === "back" || status?.emergency?.state === "closed";
  const apple = typeof navigator !== "undefined" && (/iPad|iPhone/.test(navigator.userAgent) || (navigator.platform === "MacIntel" && navigator.maxTouchPoints > 1));
  return (
    <Reveal show={on}>
      <div className={`${styles.notice} ${back ? styles.back : ""}`} role="status">
        <b className={styles.business}>{business}</b>
        <span>{back ? `${t("emergency.back")}${apple ? ` ${t("emergency.back_apple")}` : ""}` : t("emergency.mode")}</span>
      </div>
    </Reveal>
  );
}
