// apps/staff/app/login/login.sections.tsx — the login page's parts, the same in every layout; each view arranges them.
// Props in, callbacks out; no data access.
import { AnimatePresence, m } from "motion/react";
import { LogIn, MailCheck, TriangleAlert } from "lucide-react";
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

/** The two steps: the email, then the 6-digit code sent to it. Enter sends each; the sixth digit sends the code. */
export function LoginForm({ t, s, touch, rtl }: { t: T; s: LoginState; touch: boolean; rtl: boolean }) {
  const enter = rtl ? -24 : 24;   // the next step comes in from the reading direction
  return (
    <AnimatePresence mode="wait" initial={false}>
      {s.step === "email" ? (
        <m.form key="email" className={styles.form} onSubmit={s.sendCode} noValidate
          initial={{ opacity: 0, x: -enter }} animate={{ opacity: 1, x: 0 }} exit={{ opacity: 0, x: -enter }}>
          <Input label={t("email")} type="email" autoComplete="email" inputMode="email" dir="ltr" touch={touch}
            value={s.email} onChange={(e) => s.setEmail(e.target.value)} />
          <Problem t={t} error={s.error} />
          <Button type="submit" variant="primary" touch className={styles.submit} loading={s.busy} data-help="send-code">{t("send_code")}</Button>
        </m.form>
      ) : (
        <m.form key="code" className={styles.form} onSubmit={s.submitCode} noValidate
          initial={{ opacity: 0, x: enter }} animate={{ opacity: 1, x: 0 }} exit={{ opacity: 0, x: enter }}>
          <div className={styles.sent}>
            <span className={styles.sentIcon}><Icon icon={MailCheck} /></span>
            <p>{t("code_sent")} <strong dir="ltr">{s.email}</strong></p>
            <button type="button" className={styles.link} data-help="change-email" onClick={s.changeEmail}>{t("change_email")}</button>
          </div>
          <Input className={styles.code} label={t("code")} inputMode="numeric" autoComplete="one-time-code" dir="ltr" maxLength={6}
            touch value={s.code} onChange={(e) => s.setCode(e.target.value)} autoFocus />
          <Problem t={t} error={s.error} />
          <Button type="submit" variant="primary" touch className={styles.submit} loading={s.busy} data-help="log-in">{t("log_in")}</Button>
          <button type="button" className={styles.link} data-help="resend" disabled={s.resendIn > 0 || s.busy} onClick={s.resend}>
            {s.resendIn > 0 ? t("resend_in", { n: s.resendIn }) : t("resend")}
          </button>
        </m.form>
      )}
    </AnimatePresence>
  );
}

function Problem({ t, error }: { t: T; error: string | null }) {
  return error ? <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{t(error)}</p> : null;
}
