"use client";
// apps/staff/app/clock-problem.tsx — "This shop PC's clock is wrong", a line under the top bar of every screen the owner opens
// on the shop PC (LOCAL CLOCK RULE, shop-pc/server/src/computer/clock.ts): the PC's clock is more than 5 minutes off the cloud's. It
// comes with the PC's own status (one shared poll, shop-pc-move.tsx) and leaves by itself once the clock is right.
// Why: every bill gets its time from that clock. Example: Riva's PC woke up in 2020 after a power cut, and the evening's
// report of "today" showed 0. Why only the owner: they set the PC right; a waiter can do nothing about it.
import { ClockAlert } from "lucide-react";
import { Icon } from "@fasolya/ui/components/Icon";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { useT } from "@fasolya/ui/language";
import { useShopPcStatus } from "./shop-pc-move.tsx";
import styles from "./print-problem.module.css";

export function ClockProblem({ show }: { show: boolean }) {
  const t = useT();
  const wrong = useShopPcStatus()?.clockWrong;
  return (
    <Reveal show={show && !!wrong}>
      <p className={styles.line} role="alert"><Icon icon={ClockAlert} size={16} /><span>{t("clock_problem.line")}</span></p>
    </Reveal>
  );
}
