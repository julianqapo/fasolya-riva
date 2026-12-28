"use client";
// apps/customer/app/avatar.tsx — the customer's own picture, wherever it shows (Account, the phone's Account tab, the
// large screens' top bar): Fasolya's illustration, their own photo, or their initials on an orange circle when they chose
// none (CLAUDE.md section 6, The look; sql/RULES.md: CUSTOMER PHOTO RULE). Props in only.
import { useEffect, useState } from "react";
import type { Profile } from "@fasolya/services/customer";
import { initials } from "@fasolya/ui/components/MonogramBadge";
import styles from "./avatar.module.css";

/** Fasolya's own illustration: every account's picture until the customer chooses another (CUSTOMER PHOTO RULE). */
export const DEFAULT_PHOTO = "/avatar-default.png";

export function Avatar({ profile, url, size = "top" }: { profile: Pick<Profile, "name" | "photoChoice">; url?: string | null; size?: "top" | "big" | "huge" | "tab" }) {
  const cls = `${styles.av} ${styles[size]}`;
  const src = profile.photoChoice === "default" ? DEFAULT_PHOTO : profile.photoChoice === "own" ? url : null;
  const [broken, setBroken] = useState(false);
  useEffect(() => { setBroken(false); }, [src]);
  // eslint-disable-next-line @next/next/no-img-element -- a small round picture: the app's own file, or the customer's, already small
  return src && !broken ? <img className={cls} src={src} alt={profile.name} onError={() => setBroken(true)} />
    : <span className={`${cls} ${styles.ini}`} aria-label={profile.name}>{initials(profile.name)}</span>;
}
