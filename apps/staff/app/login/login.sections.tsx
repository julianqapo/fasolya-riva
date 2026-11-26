// apps/staff/app/login/login.sections.tsx — the login page's parts, the same in every layout; each view arranges them.
// Props in, callbacks out; no data access.
import { Eye, EyeOff, LogIn, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { loginHelp } from "./login.help.ts";
import type { LoginState } from "./login.logic.ts";
import styles from "./login.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Fasolya and what the app is for: the first thing a person sees before logging in. */
export function Brand({ t }: { t: T }) {
  return (
    <div className={styles.brand}>
      <span className={styles.mark} aria-hidden>F</span>
      <h1 className={styles.brandTitle}>{t("brand.title")}</h1>
      <p className={styles.brandLine}>{t("brand.line")}</p>
    </div>
  );
}

/** The page's header band (CLEAR HEADERS): what this page is, for whom, and its help. */
export function LoginHeader({ t, rtl }: { t: T; rtl: boolean }) {
  return (
    <header className={styles.header}>
      <span className={styles.headerIcon}><Icon icon={LogIn} /></span>
      <div className={styles.heading}><h2 className={styles.title}>{t("title")}</h2><p className={styles.subtitle}>{t("subtitle")}</p></div>
      <HelpButton help={loginHelp} t={t} rtl={rtl} />
    </header>
  );
}

/** The form: email, password (with Show), the answer when it fails, and Log in. Enter sends it too. */
export function LoginForm({ t, s, touch }: { t: T; s: LoginState; touch: boolean }) {
  return (
    <form className={styles.form} onSubmit={s.submit} noValidate>
      <Input label={t("email")} type="email" autoComplete="username" inputMode="email" dir="ltr" touch={touch}
        value={s.email} onChange={(e) => s.setEmail(e.target.value)} />
      <div className={styles.passwordRow}>
        <Input className={styles.password} label={t("password")} type={s.showPassword ? "text" : "password"}
          autoComplete="current-password" dir="ltr" touch={touch} value={s.password} onChange={(e) => s.setPassword(e.target.value)} />
        <button type="button" className={styles.show} data-help="show-password" aria-pressed={s.showPassword}
          aria-label={t(s.showPassword ? "hide_password" : "show_password")} onClick={s.toggleShow}>
          <Icon icon={s.showPassword ? EyeOff : Eye} />
        </button>
      </div>
      {s.error && <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{t(s.error)}</p>}
      <Button type="submit" variant="primary" touch className={styles.submit} loading={s.busy} data-help="log-in">{t("log_in")}</Button>
    </form>
  );
}
