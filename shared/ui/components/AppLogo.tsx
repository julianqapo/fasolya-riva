// shared/ui/components/AppLogo.tsx — Fasolya's logo inside a page (the login, the customer app's top bar, the install
// window), for every app: always the app's own /icon.svg, the same file as the browser tab (ui-instructions.txt section 1,
// the logo lines). The customer app serves the brand; the staff app serves its business type's logo by the address
// (vercel.json), so a new type's pages show its own logo with no change here. Never draw a letter "F" instead
// (guard: AppLogo.test.ts). It fills the box its caller sizes and rounds.
import styles from "./AppLogo.module.css";

export function AppLogo() {
  return <img className={styles.logo} src="/icon.svg" alt="" aria-hidden draggable={false} />;
}
