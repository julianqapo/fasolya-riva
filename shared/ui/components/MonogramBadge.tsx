// shared/ui/components/MonogramBadge.tsx — the business's initials in a rounded badge: the image-free stand-in for a
// logo or avatar (ui-instructions.txt sections 1 and 2). "Riva Restaurant" → "RR"; one word → its first two letters.
import styles from "./MonogramBadge.module.css";
import { initials } from "../monogram.ts";
export { initials };

export function MonogramBadge({ name }: { name: string }) {
  return <span className={styles.badge} aria-hidden>{initials(name)}</span>;
}
