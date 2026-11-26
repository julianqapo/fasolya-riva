// apps/staff/app/login/login.sections.tsx — the login page's parts, the same in every layout; each view arranges them.
// Props in, callbacks out; no data access.
import { AnimatePresence, m } from "motion/react";
import { Eye, EyeOff, LogIn, MailCheck, TriangleAlert, UserRound, Store } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Reveal, SmoothHeight } from "@fasolya/ui/components/Reveal";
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

/** Owner or Staff: the two ways in, as two tabs at the top of the card (the last one used is remembered). */
export function LoginTabs({ t, s }: { t: T; s: LoginState }) {
  return (
    <div className={styles.tabs} role="tablist" aria-label={t("title")}>
      <button type="button" role="tab" aria-selected={s.mode === "owner"} className={styles.tab} data-help="login-owner"
        onClick={() => s.setMode("owner")}><Icon icon={Store} />{t("tab.owner")}</button>
      <button type="button" role="tab" aria-selected={s.mode === "staff"} className={styles.tab} data-help="login-staff"
        onClick={() => s.setMode("staff")}><Icon icon={UserRound} />{t("tab.staff")}</button>
    </div>
  );
}

/** The form of the chosen way in. Switching tabs slides the other form in from its side, and the card glides to the
 *  new form's height (nothing changes at once). */
export function LoginForm({ t, s, touch, rtl }: { t: T; s: LoginState; touch: boolean; rtl: boolean }) {
  const side = (s.mode === "staff" ? 1 : -1) * (rtl ? -24 : 24);
  return (
    <SmoothHeight>
      <AnimatePresence mode="wait" initial={false}>
        <m.div key={s.mode} initial={{ opacity: 0, x: side }} animate={{ opacity: 1, x: 0 }} exit={{ opacity: 0, x: -side }}
          transition={{ duration: 0.18 }}>
          {s.mode === "staff" ? <StaffForm t={t} s={s} touch={touch} /> : <OwnerForm t={t} s={s} touch={touch} rtl={rtl} />}
        </m.div>
      </AnimatePresence>
    </SmoothHeight>
  );
}

/** Staff: the business's link name (kept on the device), username and password. */
function StaffForm({ t, s, touch }: { t: T; s: LoginState; touch: boolean }) {
  return (
    <form className={styles.form} onSubmit={s.signInStaff} noValidate>
      <Input label={t("slug")} autoComplete="organization" autoCapitalize="none" spellCheck={false} dir="ltr" touch={touch}
        value={s.slug} onChange={(e) => s.setSlug(e.target.value)} />
      <Input label={t("username")} autoComplete="username" autoCapitalize="none" spellCheck={false} dir="ltr" touch={touch}
        value={s.username} onChange={(e) => s.setUsername(e.target.value)} />
      <div className={styles.passwordRow}>
        <Input className={styles.password} label={t("password")} type={s.showPassword ? "text" : "password"}
          autoComplete="current-password" dir="ltr" touch={touch} value={s.password} onChange={(e) => s.setPassword(e.target.value)} />
        <button type="button" className={styles.show} data-help="show-password" aria-pressed={s.showPassword}
          aria-label={t(s.showPassword ? "hide_password" : "show_password")} onClick={s.toggleShow}>
          <Icon icon={s.showPassword ? EyeOff : Eye} />
        </button>
      </div>
      <Problem t={t} error={s.error} minutes={s.blockedMinutes} />
      <Button type="submit" variant="primary" touch className={styles.submit} loading={s.busy} data-help="staff-log-in">{t("log_in")}</Button>
    </form>
  );
}

/** The owner's two steps: the email, then the 6-digit code sent to it. Enter sends each; the sixth digit sends the code. */
function OwnerForm({ t, s, touch, rtl }: { t: T; s: LoginState; touch: boolean; rtl: boolean }) {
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

/** The answer when something fails: it opens smoothly, and closes the same way when the next try starts. */
function Problem({ t, error, minutes = 0 }: { t: T; error: string | null; minutes?: number }) {
  const text = error === "error.LOGIN_BLOCKED" && minutes ? t("error.LOGIN_BLOCKED_FOR", { n: minutes }) : error ? t(error) : "";
  return (
    <Reveal show={!!error} gap={14}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{text}</p>
    </Reveal>
  );
}
