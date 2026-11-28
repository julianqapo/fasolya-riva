// apps/customer/app/avatar.tsx — the customer's own picture, wherever it shows (Account, the phone's Account tab, the
// large screens' top bar): their photo, or their initials on an orange circle when they chose none (CLAUDE.md section 6,
// The look: the customer's own photo). Props in only.
import type { Profile } from "@fasolya/services/customer";
import { initials } from "@fasolya/ui/components/MonogramBadge";
import styles from "./avatar.module.css";

export function Avatar({ profile, size = "top" }: { profile: Pick<Profile, "name"> & { photoUrl?: string | null }; size?: "top" | "big" | "huge" | "tab" }) {
  const cls = `${styles.av} ${styles[size]}`;
  // eslint-disable-next-line @next/next/no-img-element -- a small round picture from Supabase Storage, already resized
  return profile.photoUrl ? <img className={cls} src={profile.photoUrl} alt={profile.name} /> : <span className={`${cls} ${styles.ini}`} aria-label={profile.name}>{initials(profile.name)}</span>;
}
