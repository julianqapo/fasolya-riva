// apps/customer/app/login/login.sections.tsx — the customer login page's parts, the same in every layout; each view
// arranges them. The look is the staff app's login (parked/apple-design/: Fasolya's mark and name above one centred
// card), with the customer's three steps: Face ID or email, code, name (one Face ID button: it signs in, or starts a new
// account when the phone has none of ours; a new account either way gives its name and nickname). Props in, callbacks out; no data access.
import { AnimatePresence, m } from "motion/react";
import { Info, MailCheck, ScanFace, TriangleAlert } from "lucide-react";
import { AppLogo } from "@fasolya/ui/components/AppLogo";
import { Button } from "../ui.tsx";   // the shared Button, 48px tall under a finger (ui.tsx)
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Reveal, SmoothHeight } from "@fasolya/ui/components/Reveal";
import { loginHelp } from "./login.help.ts";
import { PasskeyAbout } from "../passkey-about.tsx";
import type { LoginState } from "./login.logic.ts";
import styles from "./login.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Fasolya's mark and name: the first thing a person sees before logging in. No tagline or feature lines beside it
 *  (owner, 2026-12-20: they looked crowded and ugly beside the mark). */
export function Brand({ t }: { t: T }) {
  return (
    <div className={styles.brand}>
      <span className={styles.mark}><AppLogo /></span>
      <h1 className={styles.brandTitle}>{t("brand.title")}</h1>
    </div>
  );
}

/** The card's header (CLEAR HEADERS): "Log in", or the name step's title and line; the words cross-fade. */
export function LoginHeader({ t, rtl, s }: { t: T; rtl: boolean; s: LoginState }) {
  const naming = s.step === "name";
  return (
    <header className={styles.header}>
      <m.div key={naming ? "name" : "login"} className={styles.headerText} initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.24 }}>
        <h2 className={styles.title}>{t(naming ? "name.title" : "title")}</h2>
        {naming && <p className={styles.subtitle}>{t("name.subtitle")}</p>}
      </m.div>
      <HelpButton help={loginHelp} t={t} rtl={rtl} />
    </header>
  );
}

/** The step's form. The next step slides in from the reading direction; the card glides to the new height. */
export function LoginForm({ t, s, touch, rtl }: { t: T; s: LoginState; touch: boolean; rtl: boolean }) {
  const enter = rtl ? -24 : 24;
  return (
    <SmoothHeight>
      <AnimatePresence mode="wait" initial={false}>
      {s.step === "email" ? (
        <m.form key="email" className={styles.form} onSubmit={s.sendCode} noValidate
          initial={{ opacity: 0, x: -enter }} animate={{ opacity: 1, x: 0 }} exit={{ opacity: 0, x: -enter }} transition={{ duration: 0.18 }}>
          {/* Face ID first (PASSKEY SIGN-UP RULE: shown above the email, to encourage it); only where the browser can use it.
              One button, one tap, the finger: it signs in, or makes a new account when this phone has no passkey of ours */}
          <Reveal show={s.passkey === true} gap={0}>
            <div className={styles.passkey}>
              <Button type="button" variant="primary" touch className={styles.submit} loading={s.doing === "in"} disabled={s.busy && s.doing !== "in"}
                onClick={s.passkeyIn} data-help="passkey-in"><Icon icon={ScanFace} />{t("passkey.sign_in")}</Button>
              {/* "Is my face or fingerprint safe?": Fasolya never gets them (passkey-about.tsx) */}
              <PasskeyAbout t={t} context={t("title")} />
              <p className={styles.or}><span>{t("or_email")}</span></p>
            </div>
          </Reveal>
          <Reveal show={s.passkey === false} gap={0}>
            <p className={styles.note}><Icon icon={Info} />{t("passkey.unsupported")}</p>
          </Reveal>
          <Input label={t("email")} type="email" autoComplete="email" inputMode="email" dir="ltr" touch={touch}
            value={s.email} onChange={(e) => s.setEmail(e.target.value)} />
          <Problem t={t} error={s.error} />
          <Button type="submit" variant={s.passkey ? "subtle" : "primary"} touch className={styles.submit} loading={s.doing === "email"}
            disabled={s.busy && s.doing !== "email"} data-help="send-code">{t("send_code")}</Button>
        </m.form>
      ) : s.step === "code" ? (
        <m.form key="code" className={styles.form} onSubmit={s.submitCode} noValidate
          initial={{ opacity: 0, x: enter }} animate={{ opacity: 1, x: 0 }} exit={{ opacity: 0, x: enter }} transition={{ duration: 0.18 }}>
          <div className={styles.sent}>
            <span className={styles.sentIcon}><Icon icon={MailCheck} /></span>
            <p>{t("code_sent")} <strong><bdi dir="ltr">{s.email}</bdi></strong></p>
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
      ) : (
        <m.form key="name" className={styles.form} onSubmit={s.start} noValidate
          initial={{ opacity: 0, x: enter }} animate={{ opacity: 1, x: 0 }} exit={{ opacity: 0, x: enter }} transition={{ duration: 0.18 }}>
          {/* every new account has this step, with email or Face ID: a name and a nickname, both required (0291) */}
          <div className={styles.who}>
            {s.byPasskey ? <p>{t("name.by_passkey")}</p> : <p>{t("business.signed_in")} <strong><bdi dir="ltr">{s.email}</bdi></strong></p>}
            <button type="button" className={styles.link} data-help="change-email" onClick={s.changeEmail}>
              {t(s.byPasskey ? "name.use_email" : "change_email")}</button>
            {s.byPasskey && <p className={styles.hint}>{t("name.email_later")}</p>}
          </div>
          <Input label={t("name")} autoComplete="name" touch={touch} maxLength={80} value={s.name} onChange={(e) => s.setName(e.target.value)} autoFocus />
          <p className={`${styles.hint} ${styles.nickHint}`}>{t("name.hint")}</p>
          <Input label={t("nickname")} autoComplete="nickname" touch={touch} maxLength={30} value={s.nickname} onChange={(e) => s.setNickname(e.target.value)} />
          <p className={`${styles.hint} ${styles.nickHint}`}>{t("nickname.hint")}</p>
          <Problem t={t} error={s.error} />
          <Button type="submit" variant="primary" touch className={styles.submit} loading={s.busy} data-help="start">{t("start")}</Button>
        </m.form>
      )}
      </AnimatePresence>
    </SmoothHeight>
  );
}

function Problem({ t, error }: { t: T; error: string | null }) {
  return (
    <Reveal show={!!error} gap={8}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{error ? t(error) : ""}</p>
    </Reveal>
  );
}
