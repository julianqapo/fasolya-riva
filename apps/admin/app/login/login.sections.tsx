// apps/admin/app/login/login.sections.tsx — the admin login's parts, the same in every layout; each view arranges them: Fasolya
// Admin's mark and name above one centred card (the staff and customer logins' look), the email step, then the code step.
// Props in, callbacks out; no data access.
import { m } from "motion/react";
import { MailCheck, TriangleAlert } from "lucide-react";
import { AppLogo } from "@fasolya/ui/components/AppLogo";
import { Button } from "@fasolya/ui/components/Button";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Reveal, SmoothHeight } from "@fasolya/ui/components/Reveal";
import { loginHelp } from "./login.help.ts";
import type { LoginState } from "./login.logic.ts";
import styles from "./login.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Fasolya's mark and the app's name: the first thing an admin sees. */
export function Brand({ t }: { t: T }) {
  return (
    <div className={styles.brand}>
      <span className={styles.mark}><AppLogo /></span>
      <h1 className={styles.brandTitle}>{t("app.name")}</h1>
    </div>
  );
}

/** The card's header: "Log in" at the reading start, the "?" at its end (the card's header is this page's top bar). */
export function LoginHeader({ t, rtl }: { t: T; rtl: boolean }) {
  return (
    <header className={styles.header}>
      <div className={styles.headerText}><h2 className={styles.title}>{t("title")}</h2><p className={styles.subtitle}>{t("subtitle")}</p></div>
      <HelpButton help={loginHelp} t={t} rtl={rtl} />
    </header>
  );
}

/** The step's form. The code step slides in from the reading direction; the card glides to the new height. */
export function LoginForm({ t, s, touch, rtl }: { t: T; s: LoginState; touch: boolean; rtl: boolean }) {
  const enter = rtl ? -24 : 24;
  return (
    <SmoothHeight>
      {s.step === "email" ? (
        <m.form key="email" className={styles.form} onSubmit={s.sendCode} noValidate initial={{ opacity: 0, x: -enter }} animate={{ opacity: 1, x: 0 }}>
          <Input label={t("email")} type="email" autoComplete="email" inputMode="email" dir="ltr" touch={touch}
            value={s.email} onChange={(e) => s.setEmail(e.target.value)} />
          <Problem t={t} error={s.error} />
          <Button type="submit" variant="primary" touch={touch} className={styles.submit} loading={s.busy} data-help="send-code">{t("send_code")}</Button>
        </m.form>
      ) : (
        <m.form key="code" className={styles.form} onSubmit={s.submitCode} noValidate initial={{ opacity: 0, x: enter }} animate={{ opacity: 1, x: 0 }}>
          <div className={styles.sent}>
            <span className={styles.sentIcon}><Icon icon={MailCheck} /></span>
            <p>{t("code_sent")} <strong dir="ltr">{s.email}</strong></p>
            <button type="button" className={styles.link} data-help="change-email" onClick={s.changeEmail}>{t("change_email")}</button>
          </div>
          <Input className={styles.code} label={t("code")} inputMode="numeric" autoComplete="one-time-code" dir="ltr" maxLength={6}
            touch={touch} value={s.code} onChange={(e) => s.setCode(e.target.value)} autoFocus />
          <Problem t={t} error={s.error} />
          <Button type="submit" variant="primary" touch={touch} className={styles.submit} loading={s.busy} data-help="log-in">{t("log_in")}</Button>
          <button type="button" className={styles.link} data-help="resend" disabled={s.resendIn > 0 || s.busy} onClick={s.resend}>
            {s.resendIn > 0 ? t("resend_in", { n: s.resendIn }) : t("resend")}
          </button>
        </m.form>
      )}
    </SmoothHeight>
  );
}

function Problem({ t, error }: { t: T; error: string | null }) {
  return (
    <Reveal show={!!error} gap={16}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{error ? t(error) : ""}</p>
    </Reveal>
  );
}
