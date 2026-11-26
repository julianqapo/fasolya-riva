// apps/staff/app/login/login.view.phone.tsx — the login page on a phone: the whole screen is the form, Fasolya small at
// the top, Log in at the bottom within thumb reach. Props in, callbacks out; no data access.
import { Brand, LoginForm, LoginHeader, LoginTabs } from "./login.sections.tsx";
import type { ViewProps } from "./login.view.shared.ts";
import styles from "./login.module.css";

export function LoginPhone({ t, rtl, s }: ViewProps) {
  return (
    <main className={styles.phone}>
      <Brand t={t} />
      <LoginHeader t={t} rtl={rtl} />
      <LoginTabs t={t} s={s} />
      <LoginForm t={t} s={s} touch rtl={rtl} />
    </main>
  );
}
