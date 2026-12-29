"use client";
// shared/ui/components/PushSwitch.tsx — "Notifications on this device", in the user card's window (CLAUDE.md section 8):
// the switch and one line saying what it does now. On an iPhone or iPad in the browser it opens the install guide first
// (push works only in the app opened from the home screen); after a "no" in the browser's own question it says how to
// allow it there, naming where this browser keeps the setting (a site can never ask again); in Fasolya's Android app a button opens that
// setting itself (owner, 2026-12-22). Props in, a callback out: the app's own hook talks to the push service.
import { BellRing, Settings } from "lucide-react";
import { Button } from "./Button.tsx";
import { Icon } from "./Icon.tsx";
import { Reveal } from "./Reveal.tsx";
import { Switch } from "./Switch.tsx";
import { useT } from "../language.tsx";
import type { Dictionary, Language } from "../i18n.ts";
import { useInstall } from "../install-state.tsx";
import { blockedPlaceHere, inAndroidApp } from "../install.ts";
import { useLayoutClass } from "../useLayoutClass.ts";
import styles from "./PushSwitch.module.css";

export type PushSwitchProps = {
  state: "unsupported" | "needs_install" | "blocked" | "off" | "on" | "loading";
  busy: boolean;
  problem: string | null;     // an error code from the last tap (error.<code> in words or shared/ui/i18n), or null
  words?: Record<Language, Dictionary>;   // optional app dictionary so app-specific error codes (and app-appropriate NO_PERMISSION) translate
  onToggle: (on: boolean) => void;
  onSettings?: () => void;    // opens the device's own notification settings (the Android app; a web page cannot)
};

export function PushSwitch({ state, busy, problem, words, onToggle, onSettings }: PushSwitchProps) {
  const t = useT(words);
  const install = useInstall();
  const touch = useLayoutClass() !== "desktop";
  const off = state === "unsupported" || state === "blocked" || state === "loading";
  return (
    <div className={styles.box}>
      <div className={styles.row}>
        <Icon icon={BellRing} size={18} />
        <Switch className={styles.fill} on={state === "on"} label={t("push.label")} touch={touch} disabled={off || busy}
          onChange={(on) => (state === "needs_install" ? install?.open(null) : onToggle(on))} />
      </div>
      {/* off: what turning it on brings; a customer hears about their own order, staff about new orders */}
      <p className={styles.hint}>{t(state === "off" || state === "loading" ? (install?.audience === "customer" ? "push.customer_line" : "push.hint.off")
        : state === "blocked" ? (onSettings ? "push.blocked.here" : `push.blocked.${blockedPlaceHere() ?? "bar"}`) : state === "unsupported" && inAndroidApp() ? "push.hint.android_app" : `push.hint.${state}`)}</p>
      <Reveal show={state === "blocked" && !!onSettings} gap={4}>{state === "blocked" && onSettings &&
        <div className={styles.settings}><Button touch={touch} viewOnlyOk data-help="obvious" onClick={onSettings}><Icon icon={Settings} size={16} />{t("push.open_settings")}</Button></div>}</Reveal>
      {/* blocked: the line above already says it, so the browser's "no" is not said twice */}
      <Reveal show={!!problem && state !== "blocked"} gap={4}><p className={styles.problem} role="alert">{problem ? t(`error.${problem}`) : ""}</p></Reveal>
    </div>
  );
}
