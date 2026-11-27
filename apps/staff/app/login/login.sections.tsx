// apps/staff/app/login/login.sections.tsx — the login page's parts, the same in every layout; each view arranges them.
// Props in, callbacks out; no data access.
import { m } from "motion/react";
import { Eye, EyeOff, LogIn, MailCheck, TriangleAlert, UserRound, Store, Building2, Info } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Reveal, SmoothHeight } from "@fasolya/ui/components/Reveal";
import { Select } from "@fasolya/ui/components/Select";
import { CURRENCIES, TIME_ZONES } from "./login.business.ts";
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

/** The phone's top bar (CLEAR HEADERS): what this screen is, in one short line, and its help. */
export function PhoneBar({ t, rtl }: { t: T; rtl: boolean }) {
  return (
    <header className={styles.phoneBar}>
      <div className={styles.phoneBarText}><h1>{t("title")}</h1><p>{t("subtitle")}</p></div>
      <HelpButton help={loginHelp} t={t} rtl={rtl} />
    </header>
  );
}

/** One line under the tabs saying how the chosen way in works; it cross-fades when the tab changes. */
export function ModeHint({ t, s }: { t: T; s: LoginState }) {
  return (
    <m.p key={s.mode} className={styles.modeHint} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.2 }}>
      {t(s.mode === "staff" ? "hint.staff" : "hint.owner")}
    </m.p>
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
      {/* a new key starts the slide-in each time; the card glides to the new height (a waiting exit could get stuck and
          keep the old form on screen, so the old one simply gives way) */}
      <m.div key={s.mode} initial={{ opacity: 0, x: side }} animate={{ opacity: 1, x: 0 }} transition={{ duration: 0.22 }}>
        {s.mode === "staff" ? <StaffForm t={t} s={s} touch={touch} /> : <OwnerForm t={t} s={s} touch={touch} rtl={rtl} />}
      </m.div>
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
  if (s.step === "business") return <BusinessStep t={t} s={s} touch={touch} rtl={rtl} />;
  const enter = rtl ? -24 : 24;   // the next step comes in from the reading direction
  return (
    <>
      {s.step === "email" ? (
        <m.form key="email" className={styles.form} onSubmit={s.sendCode} noValidate
          initial={{ opacity: 0, x: -enter }} animate={{ opacity: 1, x: 0 }}>
          <Input label={t("email")} type="email" autoComplete="email" inputMode="email" dir="ltr" touch={touch}
            value={s.email} onChange={(e) => s.setEmail(e.target.value)} />
          <Problem t={t} error={s.error} />
          <Button type="submit" variant="primary" touch className={styles.submit} loading={s.busy} data-help="send-code">{t("send_code")}</Button>
        </m.form>
      ) : (
        <m.form key="code" className={styles.form} onSubmit={s.submitCode} noValidate
          initial={{ opacity: 0, x: enter }} animate={{ opacity: 1, x: 0 }}>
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
    </>
  );
}

/** A new owner's last step (BUSINESS REGISTRATION RULE): the business's name, its link name (suggested from the name),
 *  the base currency (never chosen for them; "Create my business" stays off until they choose, with the reason shown:
 *  BASE CURRENCY IS A REQUIRED SIGN-UP STEP) and the time zone (the device's own). The business type is this address. */
function BusinessStep({ t, s, touch, rtl }: { t: T; s: LoginState; touch: boolean; rtl: boolean }) {
  const zones = [...new Set([s.timezone, ...TIME_ZONES])];
  return (
    <m.form key="business" className={styles.form} onSubmit={s.createBusiness} noValidate
      initial={{ opacity: 0, x: rtl ? -24 : 24 }} animate={{ opacity: 1, x: 0 }}>
      <div className={styles.sent}>
        <span className={styles.sentIcon}><Icon icon={Building2} /></span>
        <p><strong>{t("business.title")}</strong></p>
        <p>{t("business.signed_in")} <strong dir="ltr">{s.email}</strong></p>
        <button type="button" className={styles.link} data-help="leave-sign-up" onClick={s.leaveSignUp}>{t("change_email")}</button>
      </div>
      <Input label={t("business.name")} touch={touch} value={s.bizName} maxLength={120} onChange={(e) => s.setBizName(e.target.value)} />
      <Input label={t("business.slug")} touch={touch} dir="ltr" autoCapitalize="none" spellCheck={false} maxLength={40}
        value={s.bizSlug} onChange={(e) => s.setBizSlug(e.target.value)} />
      <p className={styles.hint} dir="ltr">go.fasolya.com/<strong>{s.bizSlug || "…"}</strong></p>
      <Select label={t("business.currency")} touch={touch} placeholder={t("business.choose")} value={s.currency}
        onChange={(e) => s.setCurrency(e.target.value)}
        options={CURRENCIES.map((c) => ({ value: c.code, label: `${c.code} · ${t(`currency.${c.code}`)}` }))} />
      <p className={styles.explain}><Icon icon={Info} /><span>{t("business.currency_why")}</span></p>
      <Select label={t("business.timezone")} touch={touch} value={s.timezone} onChange={(e) => s.setTimezone(e.target.value)}
        options={zones.map((z) => ({ value: z, label: z.replace("_", " ") }))} />
      <Problem t={t} error={s.error} />
      <Button type="submit" variant="primary" touch className={styles.submit} loading={s.busy} disabled={!s.currency}
        data-help="create-business">{t("business.create")}</Button>
    </m.form>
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
