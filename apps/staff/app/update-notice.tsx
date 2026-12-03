"use client";
// apps/staff/app/update-notice.tsx — "A new version is downloaded", a line under the top bar of every screen the owner opens on
// the shop PC (CLAUDE.md section 2, When the shop PC installs; owner, 2026-12-03): nothing installs by itself, so the owner is
// told and chooses the moment (Settings, Business, Update now). A version withdrawn by Fasolya says it has a problem, in red.
// It comes with the PC's own status (one shared poll, shop-pc-move.tsx) and leaves by itself once the version is installed.
// Why only the owner: Update now is theirs; a waiter can do nothing about it.
import { Download, TriangleAlert } from "lucide-react";
import { Icon } from "@fasolya/ui/components/Icon";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { useT } from "@fasolya/ui/language";
import { useShopPcStatus } from "./shop-pc-move.tsx";
import problem from "./print-problem.module.css";
import styles from "./staff-shell.module.css";

export function UpdateNotice({ show }: { show: boolean }) {
  const t = useT();
  const update = useShopPcStatus()?.update;
  return (
    <Reveal show={show && !!update}>
      {update && (
        <p className={update.back ? problem.line : styles.notice} role="status"><Icon icon={update.back ? TriangleAlert : Download} size={16} />
          <span>{t(update.back ? "update_ready.back" : "update_ready.line", { v: update.version })}</span></p>
      )}
    </Reveal>
  );
}
