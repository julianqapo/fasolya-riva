// apps/staff/app/login/login.view.tablet.tsx — the login page on a tablet: Fasolya above one centred card, sized for
// fingers. Props in, callbacks out; no data access.
import { Brand, LoginForm, LoginHeader, LoginTabs } from "./login.sections.tsx";
import type { ViewProps } from "./login.view.shared.ts";
import styles from "./login.module.css";

export function LoginTablet({ t, rtl, s }: ViewProps) {
  return (
    <main className={styles.tablet}>
      <Brand t={t} />
      <div className={styles.card}><LoginHeader t={t} rtl={rtl} /><LoginTabs t={t} s={s} /><LoginForm t={t} s={s} touch rtl={rtl} /></div>
    </main>
  );
}
