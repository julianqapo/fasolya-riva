// apps/staff/app/login/login.sections.tsx — the login page's parts, the same in every layout; each view arranges them.
// Props in, callbacks out; no data access.
import { m } from "motion/react";
import { Eye, EyeOff, MailCheck, TriangleAlert, Coins, ArrowLeftRight, Lock, RotateCcw, CircleCheck, ChevronDown, Clock, Download, Tablet } from "lucide-react";
import { AppLogo } from "@fasolya/ui/components/AppLogo";
import { Button } from "@fasolya/ui/components/Button";
import { Checkbox } from "@fasolya/ui/components/Checkbox";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal, SmoothHeight } from "@fasolya/ui/components/Reveal";
import { Select } from "@fasolya/ui/components/Select";
import { useLanguage } from "@fasolya/ui/language";
import { useStored } from "@fasolya/ui/stored";
import { downloadPage } from "../unknown-address/unknown-address.logic.ts";
import { InstallWindow } from "@fasolya/ui/components/InstallGuide";
import { useInstall } from "@fasolya/ui/install-state";
import { CURRENCIES, TIME_ZONES } from "./login.business.ts";
import { loginHelp } from "./login.help.ts";
import type { LoginState } from "./login.logic.ts";
import styles from "./login.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Fasolya and what the app is for: the first thing a person sees before logging in. `compact` (creating the business,
 *  which needs the height): the mark beside the name, smaller, without the line; it glides there (layout animation:
 *  only transforms), so nothing jumps. */
export function Brand({ t, compact = false }: { t: T; compact?: boolean }) {
  return (
    <m.div layout className={`${styles.brand} ${compact ? styles.brandCompact : ""}`} transition={{ duration: 0.3, ease: [0.22, 1, 0.36, 1] }}>
      <m.span layout className={styles.mark}><AppLogo /></m.span>
      <m.h1 layout className={styles.brandTitle}>{t("brand.title")}</m.h1>
      <Reveal show={!compact}><p className={styles.brandLine}>{t("brand.line")}</p></Reveal>
    </m.div>
  );
}

/** True while a new owner creates their business: the card then is that step alone, wider where the screen allows. */
export const creatingBusiness = (s: LoginState) => s.mode === "owner" && s.step === "business";

/** The login's header (CLEAR HEADERS), as the studio draws it: "Log in" at the reading start, its help at the end (what the
 *  page is for is the line under Fasolya's name). While a new owner creates their business it says so instead, with its
 *  line, and the words cross-fade. */
export function LoginHeader({ t, rtl, s }: { t: T; rtl: boolean; s: LoginState }) {
  const biz = creatingBusiness(s);
  return (
    <header className={styles.header}>
      <m.div key={biz ? "business" : "login"} className={styles.headerText} initial={{ opacity: 0, y: 6 }} animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.24 }}>
        <h2 className={styles.title}>{t(biz ? "business.title" : "title")}</h2>
        {biz && <p className={styles.subtitle}>{t("business.subtitle")}</p>}
      </m.div>
      <HelpButton help={loginHelp} t={t} rtl={rtl} />
    </header>
  );
}

/** The app for the shop's computer: opens the website's Download window, which says what it is for (owner, 2026-12-21).
 *  Not on a shop PC's own address, where it is already installed, nor while a new owner creates their business. */
export function ShopPcLink({ t, s }: { t: T; s: LoginState }) {
  const { language } = useLanguage();
  return (
    <Reveal show={!s.atPc && !creatingBusiness(s)} className={styles.shopPc}>
      <a className={styles.link} data-help="pc-download" href={downloadPage(language)} target="_blank" rel="noopener">
        <Icon icon={Download} size={16} />{t("shop_pc")}</a>
    </Reveal>
  );
}

/** On an Android device at a shop PC's address: opens the install window, which says when to use the Android app and when the web app
 *  (owner, 2026-12-22). In the place of the shop computer's link, never beside it. */
export function AndroidAppLink({ t, s }: { t: T; s: LoginState }) {
  const install = useInstall();
  return (
    <>
      <Reveal show={!!install?.android && s.atPc && !creatingBusiness(s)} className={styles.shopPc}>
        <button type="button" className={styles.link} data-help="android-app" onClick={(e) => install?.open(e.currentTarget.getBoundingClientRect())}>
          <Icon icon={Tablet} size={16} />{t("android_app")}</button>
      </Reveal>
      {install && <InstallWindow />}
    </>
  );
}

/** Owner | Staff and the line on how each works; they close smoothly while a new owner creates their business (they
 *  are already signed in, so the choice means nothing there) and open again if they go back. */
export function LoginChoice({ t, s }: { t: T; s: LoginState }) {
  return (
    <Reveal show={!creatingBusiness(s)} gap={16} className={styles.choice}>
      <LoginTabs t={t} s={s} />
      <ModeHint t={t} s={s} />
    </Reveal>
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
        onClick={() => s.setMode("owner")}>{t("tab.owner")}</button>
      <button type="button" role="tab" aria-selected={s.mode === "staff"} className={styles.tab} data-help="login-staff"
        onClick={() => s.setMode("staff")}>{t("tab.staff")}</button>
    </div>
  );
}

/** The form of the chosen way in. Switching tabs slides the other form in from its side, and the card glides to the
 *  new form's height (nothing changes at once). */
/** `compact`: a phone, where the currency card folds to its title so the step fits the screen. */
export function LoginForm({ t, s, touch, rtl, compact = false }: { t: T; s: LoginState; touch: boolean; rtl: boolean; compact?: boolean }) {
  const side = (s.mode === "staff" ? 1 : -1) * (rtl ? -24 : 24);
  return (
    <SmoothHeight>
      {/* a new key starts the slide-in each time; the card glides to the new height (a waiting exit could get stuck and
          keep the old form on screen, so the old one simply gives way) */}
      <m.div key={s.mode} initial={{ opacity: 0, x: side }} animate={{ opacity: 1, x: 0 }} transition={{ duration: 0.22 }}>
        {s.mode === "staff" ? <StaffForm t={t} s={s} touch={touch} /> : <OwnerForm t={t} s={s} touch={touch} rtl={rtl} compact={compact} />}
      </m.div>
    </SmoothHeight>
  );
}

/** Staff: the business's link name (kept on the device), username and password. On a shop PC's own address no link name:
 *  the PC serves one business and fills in its own (owner, 2026-12-05). */
function StaffForm({ t, s, touch }: { t: T; s: LoginState; touch: boolean }) {
  return (
    <form className={styles.form} onSubmit={s.signInStaff} noValidate>
      {!s.atPc && <Input label={t("slug")} autoComplete="organization" autoCapitalize="none" spellCheck={false} dir="ltr" touch={touch}
        value={s.slug} onChange={(e) => s.setSlug(e.target.value)} />}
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
function OwnerForm({ t, s, touch, rtl, compact }: { t: T; s: LoginState; touch: boolean; rtl: boolean; compact: boolean }) {
  if (s.step === "business") return <BusinessStep t={t} s={s} touch={touch} rtl={rtl} compact={compact} />;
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
          {/* one slim row: where the code went, and the way to change it (the code field gets the height) */}
          <div className={styles.sent}>
            <span className={styles.sentIcon}><Icon icon={MailCheck} size={18} /></span>
            <p>{t("code_sent")}<strong><bdi dir="ltr">{s.email}</bdi></strong></p>
            <button type="button" className={styles.link} data-help="change-email" onClick={s.changeEmail}>{t("change_email")}</button>
          </div>
          <Input className={styles.code} label={t("code")} inputMode="numeric" autoComplete="one-time-code" dir="ltr" maxLength={6}
            touch value={s.code} onChange={(e) => s.setCode(e.target.value)} autoFocus />
          <Problem t={t} error={s.error} />
          {/* resend at the reading start, Log in at the end: one row, as a window's footer */}
          <div className={styles.actions}>
            <button type="button" className={styles.link} data-help="resend" disabled={s.resendIn > 0 || s.busy} onClick={s.resend}>
              {s.resendIn > 0 ? t("resend_in", { n: s.resendIn }) : t("resend")}
            </button>
            <Button type="submit" variant="primary" touch className={styles.submit} loading={s.busy} data-help="log-in">{t("log_in")}</Button>
          </div>
        </m.form>
      )}
    </>
  );
}

/** A new owner's last step (BUSINESS REGISTRATION RULE): the business's name, its link name (suggested from the name),
 *  the base currency (never chosen for them; "Create my business" stays off until they choose, with the reason shown:
 *  BASE CURRENCY IS A REQUIRED SIGN-UP STEP) and the time zone (the device's own, suggested, each city with its clock
 *  now): it never changes after sign-up, so "Create my business" first opens a window where the owner ticks that they
 *  checked it (owner, 2026-12-20). The business type is this address. */
function BusinessStep({ t, s, touch, rtl, compact }: { t: T; s: LoginState; touch: boolean; rtl: boolean; compact: boolean }) {
  const zones = [...new Set([s.timezone, ...TIME_ZONES])];
  return (
    <m.form key="business" className={`${styles.form} ${styles.business}`} onSubmit={s.createBusiness} noValidate
      initial={{ opacity: 0, x: rtl ? -24 : 24 }} animate={{ opacity: 1, x: 0 }}>
      <div className={styles.who}>
        <p>{t("business.signed_in")} <strong><bdi dir="ltr">{s.email}</bdi></strong></p>
        <button type="button" className={styles.link} data-help="leave-sign-up" onClick={s.leaveSignUp}>{t("change_email")}</button>
      </div>
      <div className={styles.fields}>
        <Input label={t("business.name")} touch={touch} value={s.bizName} maxLength={120} onChange={(e) => s.setBizName(e.target.value)} />
        <Input label={t("business.slug")} touch={touch} dir="ltr" autoCapitalize="none" spellCheck={false} maxLength={40}
          value={s.bizSlug} onChange={(e) => s.setBizSlug(e.target.value)} />
        <p className={styles.hint}><bdi dir="ltr">go.fasolya.com/<strong>{s.bizSlug || "…"}</strong></bdi></p>
        <div className={styles.pair}>
          <Select label={t("business.currency")} touch={touch} placeholder={t("business.choose")} value={s.currency}
            onChange={(e) => s.setCurrency(e.target.value)}
            options={CURRENCIES.map((c) => ({ value: c.code, label: `${c.code} · ${t(`currency.${c.code}`)}` }))} />
          <Select label={t("business.timezone")} touch={touch} value={s.timezone} onChange={(e) => s.setTimezone(e.target.value)}
            options={zones.map((z) => ({ value: z, label: `${zoneCity(z)} · ${s.zoneTime(z)}` }))} />
        </div>
      </div>
      <CurrencyWhy t={t} collapsible={compact} />
      <div className={styles.finish}>
        <Problem t={t} error={s.confirming ? null : s.error} />
        <Button type="submit" variant="primary" touch className={styles.submit} loading={s.busy} disabled={!s.currency}
          data-help="create-business">{t("business.create")}</Button>
      </div>
      <ZoneConfirm t={t} s={s} touch={touch} />
    </m.form>
  );
}

/** "Create my business" first opens this window: the time zone with its clock, that it can never be changed, and the
 *  tick that must be ticked before Create (owner, 2026-12-20). Its steps are in the page's help (help={null}). */
function ZoneConfirm({ t, s, touch }: { t: T; s: LoginState; touch: boolean }) {
  const city = zoneCity(s.timezone);
  return (
    <Modal open={s.confirming} onClose={s.closeConfirm} help={null} icon={Clock} title={t("zone.title")} context={t("business.title")}
      closeLabel={t("close")}
      footer={<>
        <Button type="button" touch={touch} data-help="obvious" onClick={s.closeConfirm} disabled={s.busy}>{t("zone.back")}</Button>
        <Button type="button" variant="primary" touch={touch} data-help="zone-create" loading={s.busy} disabled={!s.zoneConfirmed}
          onClick={s.confirmCreate}>{t("business.create")}</Button>
      </>}>
      <div className={styles.zone}>
        <p className={styles.zoneNow}><span>{city}</span><span className="numeric">{s.zoneTime(s.timezone)}</span></p>
        <p className={styles.zoneLock}><Icon icon={Lock} size={18} />{t("zone.never")}</p>
        <p className={styles.zoneWhy}>{t("zone.why")}</p>
        <Checkbox touch={touch} data-help="zone-confirm" checked={s.zoneConfirmed} onChange={s.setZoneConfirmed}
          label={t("zone.confirm", { city, time: s.zoneTime(s.timezone) })} />
        <Problem t={t} error={s.confirming ? s.error : null} />
      </div>
    </Modal>
  );
}

/** A time zone shown by its city ("Asia/Baghdad" → "Baghdad"): short enough for the field beside the currency, and
 *  never cut in the middle in a right-to-left language. */
const zoneCity = (zone: string) => (zone.split("/").pop() ?? zone).replaceAll("_", " ");

/** Why the base currency must be chosen now (BUSINESS REGISTRATION RULE), as its own card: a header band, then one
 *  short line per fact with its icon, and the advice at the end set apart. Beside the form on a wide screen, under it on
 *  a narrow one. On a phone it folds to its header (COLLAPSES TO FOCUS), so the step fits the screen: the header is then
 *  a button that opens it smoothly, and the choice is remembered on the device. */
function CurrencyWhy({ t, collapsible }: { t: T; collapsible: boolean }) {
  const [stored, setStored] = useStored("fasolya:panel:login/currency-why", "closed");
  const open = !collapsible || stored === "open";
  const points = [[Coins, "why.counted"], [ArrowLeftRight, "why.converted"], [Lock, "why.fixed"], [RotateCcw, "why.prices"]] as const;
  const head = (
    <>
      <span className={styles.whyIcon}><Icon icon={Coins} /></span>
      <strong className={styles.whyTitle}>{t("why.title")}</strong>
    </>
  );
  return (
    <aside className={styles.why}>
      {collapsible ? (
        <button type="button" className={`${styles.whyHead} ${styles.whyToggle}`} aria-expanded={open} data-help="currency-why"
          onClick={(e) => {
            setStored(open ? "closed" : "open");
            // opened: once it has glided open, bring it into view inside the card (the card scrolls, never the page)
            const card = e.currentTarget.closest("aside");
            if (!open) setTimeout(() => card?.scrollIntoView({ block: "nearest", behavior: "smooth" }), 280);
          }}>
          {head}<m.span className={styles.whyChevron} animate={{ rotate: open ? 180 : 0 }}><Icon icon={ChevronDown} /></m.span>
        </button>
      ) : <div className={styles.whyHead}>{head}</div>}
      <Reveal show={open} gap={12}>
        <div className={styles.whyBody}>
          <p className={styles.whyRequired}>{t("why.required")}</p>
          <ul className={styles.whyList}>
            {points.map(([icon, key]) => <li key={key}><Icon icon={icon} size={18} /><span>{t(key)}</span></li>)}
          </ul>
          <p className={styles.whyChoose}><Icon icon={CircleCheck} size={18} />{t("why.choose")}</p>
        </div>
      </Reveal>
    </aside>
  );
}

/** The answer when something fails: it opens smoothly, and closes the same way when the next try starts. */
function Problem({ t, error, minutes = 0 }: { t: T; error: string | null; minutes?: number }) {
  const text = error === "error.LOGIN_BLOCKED" && minutes ? t("error.LOGIN_BLOCKED_FOR", { n: minutes }) : error ? t(error) : "";
  return (
    <Reveal show={!!error} gap={16}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{text}</p>
    </Reveal>
  );
}
