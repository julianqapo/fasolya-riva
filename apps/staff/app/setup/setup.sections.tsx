// apps/staff/app/setup/setup.sections.tsx — the setup page's parts, the same in every layout; each view arranges them:
// Fasolya's mark, then one card with its header and the stage this PC is in (CLAUDE.md section 2, Installation and pairing):
// the form a staff member asks with, waiting for the owner, approved, copying the business, ready, or switched off.
// Each stage cross-fades into the next. Props in, callbacks out; no data access.
import { m } from "motion/react";
import { CircleCheck, Eye, EyeOff, Hourglass, Server, ServerOff, TriangleAlert, Download, ShieldCheck } from "lucide-react";
import { AppLogo } from "@fasolya/ui/components/AppLogo";
import { ProgressBar } from "@fasolya/ui/components/ProgressBar";
import { QrCode } from "@fasolya/ui/components/QrCode";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { formatDateTime, formatNumber, type Language } from "@fasolya/ui/i18n";
import { retryHelps } from "@fasolya/services/errors";
import { businessZone } from "@fasolya/services/zone";
import { appAddress, photoBar } from "@fasolya/services/shop-pc";
import { setupHelp } from "./setup.help.ts";
import { setupErrorKey, type SetupState } from "./setup.logic.ts";
import styles from "./setup.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: SetupState; touch: boolean };

/** Fasolya and what this page is for. */
export function Brand({ t }: { t: T }) {
  return (
    <div className={styles.brand}>
      <span className={styles.mark}><AppLogo /></span>
      <h1 className={styles.brandTitle}>{t("brand.title")}</h1>
      <p className={styles.brandLine}>{t("brand.line")}</p>
    </div>
  );
}

/** The card's header (CLEAR HEADERS): its title and the help at its end. */
export function SetupHeader({ t, rtl }: { t: T; rtl: boolean }) {
  return (
    <header className={styles.header}>
      <h2 className={styles.title}>{t("title")}</h2>
      <HelpButton help={setupHelp} t={t} rtl={rtl} />
    </header>
  );
}

/** The stage this PC is in; a new stage fades in (its key). */
export function Stage({ t, language, s, touch }: P) {
  const st = s.status;
  if (!st) {
    return s.loadError ? <Failed t={t} code={s.loadError} onRetry={s.retry} touch={touch} /> : <Skeleton height={120} radius={12} />;
  }
  return (
    <m.div key={st.stage} className={styles.stage} initial={{ opacity: 0, y: 8 }} animate={{ opacity: 1, y: 0 }} transition={{ duration: 0.24 }}>
      {st.stage === "unpaired" ? <AskForm t={t} s={s} touch={touch} />
        : st.stage === "waiting" ? <Waiting t={t} language={language} s={s} />
        : st.stage === "request_gone" ? <Gone t={t} s={s} touch={touch} />
        : st.stage === "approved" ? <Approved t={t} language={language} s={s} touch={touch} />
        : st.stage === "preparing" ? <Copying t={t} language={language} s={s} touch={touch} />
        : st.stage === "ready" ? <Ready t={t} language={language} s={s} touch={touch} />
        : st.stage === "replaced" ? <Replaced t={t} language={language} s={s} touch={touch} />
        : <Closed t={t} language={language} s={s} touch={touch} />}
      {/* what went wrong while it works on its own (no internet, a copy that must be tried again) */}
      {/* the open Start again or Sign out form is the answer to LOCAL_NOT_EMPTY, so that message makes room for it */}
      {/* not asked yet: only what keeps this PC from knowing its business. Example: the router is slower than the PC after a power
          cut, and without the line the login looks as if the PC had forgotten the shop */}
      <Problem t={t} error={st.problem && (st.stage !== "unpaired" || st.problem === "CLOCK_WRONG" || (st.problem === "CLOUD_UNREACHABLE" && !s.error)) && !((s.againOpen || s.signOutOpen) && st.problem === "LOCAL_NOT_EMPTY") ? setupErrorKey(st.problem) : null} />
      <Reveal show={st.problem === "PC_OLDER"}><Older t={t} s={s} touch={touch} /></Reveal>
      {/* the PC stopped answering while this page shows its last answer: said at once, gone with the next answer. Why: with the
          program stopped (an update restarting it, a crash) the page kept saying Ready, with its QR code (owner, 2026-12-10).
          Not while this page itself started a restart (Start again rebuilds the database, Update now restarts the program):
          the button's spinner says that */}
      <Problem t={t} error={s.busy || s.updating ? null : s.loadError} />
    </m.div>
  );
}

/** This PC's program is too old to copy the business: the new version downloads by itself, and whoever sits at the PC installs it
 *  (nobody can log in yet); on a tablet it says where. A version to go back to (withdrawn) would not help, so it is not offered. */
function Older({ t, s, touch }: Omit<P, "language">) {
  const st = s.status!, next = st.update && !st.update.back ? st.update.version : null;
  // why it does not come, when it cannot, in place of "Looking…": without it the page looked for good, e.g. on a full disk
  const why = !next && st.updateProblem ? setupErrorKey(st.updateProblem) : null;
  return (
    <div className={styles.form}>
      <Reveal show={!why}><p className={styles.hint} role="status">{!next ? t("older.looking") : s.updating ? t("older.updating")
        : t(st.updateHere ? "older.ready" : "older.elsewhere", { v: next })}</p></Reveal>
      <Reveal show={!!next && st.updateHere}>
        <div className={styles.actions}><Button variant="primary" touch={touch} loading={s.updating} data-help="setup-update" onClick={() => void s.update()}>{t("older.update")}</Button></div>
      </Reveal>
      <Problem t={t} error={s.error ?? why} />
    </div>
  );
}

/** A stage told in a few short lines under its icon and title (NO WALLS OF TEXT). */
/** aside: on a short screen these lines step aside (FITS THE SCREEN), for the network choice under them */
function Lines({ icon, tone, title, lines, aside = false, more = [], showMore = true, moreShort = false }: { icon: typeof Server; tone: "ok" | "wait" | "danger";
  title: string; lines: string[]; aside?: boolean; more?: string[]; showMore?: boolean; moreShort?: boolean }) {
  return (
    <div className={`${styles.lines} ${aside ? styles.asideShort : ""}`}>
      <span className={`${styles.stageIcon} ${styles[tone]}`}><Icon icon={icon} /></span>
      <b className={styles.stageTitle}>{title}</b>
      {lines.map((l) => <p key={l} className={styles.line}>{l}</p>)}
      {/* lines that slide away while something more urgent needs the room (the network question) */}
      {more.length > 0 && <Reveal show={showMore} gap={8}><div className={`${styles.lines} ${moreShort ? styles.moreShort : ""}`}>{more.map((l) => <p key={l} className={styles.line}>{l}</p>)}</div></Reveal>}
    </div>
  );
}

/** A staff member asks for this PC with their own login: the business's link name, username and password. */
function AskForm({ t, s, touch }: Omit<P, "language">) {
  return (
    <form className={styles.form} onSubmit={s.ask} noValidate>
      <p className={`${styles.hint} ${styles.askHint}`}>{t("ask.hint")}</p>
      <Input label={t("slug")} autoComplete="organization" autoCapitalize="none" spellCheck={false} dir="ltr" touch={touch}
        value={s.slug} onChange={(e) => s.setSlug(e.target.value)} />
      <Input label={t("username")} autoComplete="username" autoCapitalize="none" spellCheck={false} dir="ltr" touch={touch}
        value={s.username} onChange={(e) => s.setUsername(e.target.value)} />
      <div className={styles.passwordRow}>
        <Input className={styles.password} label={t("password")} type={s.showPassword ? "text" : "password"} autoComplete="current-password" dir="ltr"
          touch={touch} value={s.password} onChange={(e) => s.setPassword(e.target.value)} />
        <button type="button" className={styles.show} data-help="show-password" aria-pressed={s.showPassword}
          aria-label={t(s.showPassword ? "hide_password" : "show_password")} onClick={s.toggleShow}>
          <Icon icon={s.showPassword ? EyeOff : Eye} />
        </button>
      </div>
      <Problem t={t} error={s.error} minutes={s.blockedMinutes} />
      <Button type="submit" variant="primary" touch className={styles.submit} loading={s.busy} data-help="setup-ask">{t("ask")}</Button>
    </form>
  );
}

/** Waiting for the owner: who asked and when, and where the owner answers. */
function Waiting({ t, language, s }: Omit<P, "touch">) {
  const st = s.status!;
  const at = st.askedAt ? formatDateTime(st.askedAt, language, businessZone(), { hour: "2-digit", minute: "2-digit", hourCycle: "h23" }) : "";
  return <Lines icon={Hourglass} tone="wait" title={t("waiting.title")} lines={[t("waiting.asked", { name: st.askedBy ?? "", time: at, slug: st.slug ?? "" }),
    t("waiting.where")]} />;
}

/** The owner said no, or another PC asked after this one: this PC may ask again. */
function Gone({ t, s, touch }: Omit<P, "language">) {
  return (
    <>
      <Lines icon={TriangleAlert} tone="danger" title={t("gone.title")} lines={[t("gone.line")]} />
      <Button variant="primary" touch={touch} className={styles.submit} loading={s.busy} data-help="setup-again" onClick={() => void s.startOver()}>{t("again")}</Button>
      <Problem t={t} error={s.error} />
    </>
  );
}

/** Copying the business: the shared bar with its percentage, "1,240 of 3,000 records" and the time left, rising every
 *  second as the page asks again (ProgressBar). A cloud that does not say the total counts the tables done of all instead. */
function Copying({ t, language, s, touch }: P) {
  const p = s.status!.progress;
  // stopped until this PC is updated (Older): a bar with "time left" would say it goes on
  const stopped = s.status!.problem === "PC_OLDER";
  return (
    <>
      <Reveal show={!s.signOutOpen}>
        <div className={styles.stage}>
          <Lines icon={Download} tone="wait" title={t("copying.title")} lines={[t("copying.line")]} />
          <Reveal show={!stopped}>
            {p ? <ProgressBar label={t("copying.title")} done={p.total !== null ? p.rows : p.tablesDone} total={p.total ?? p.tables}
                detail={p.total !== null ? t("copying.of", { done: formatNumber(p.rows, language), total: formatNumber(p.total, language) })
                  : t("copying.count", { n: formatNumber(p.rows, language) })} />
              : <p className={styles.count}>{t("copying.start")}</p>}
          </Reveal>
        </div>
      </Reveal>
      {s.status?.signOut && <SignOut t={t} language={language} s={s} touch={touch} />}
    </>
  );
}

/** Business closed: no logins are accepted, so on this PC itself the owner can sign out and wipe it without a password. */
function Closed({ t, language, s, touch }: P) {
  return (
    <>
      <Lines icon={ServerOff} tone="danger" title={t("closed.title")} lines={[t("closed.line")]} />
      {s.status?.signOut && <SignOut t={t} language={language} s={s} touch={touch} />}
    </>
  );
}

/** Switched off: no more orders; staff still log in to read what never reached the cloud (UNSENT CHANGES screen); the
 *  owner may start this PC again (TRYING HYBRID AGAIN) or sign it out for good. */
function Replaced({ t, language, s, touch }: P) {
  const hasLocal = s.status?.signOut?.localCopy ?? true;
  return (
    <>
      <Reveal show={!s.signOutOpen}>
        <div className={styles.stage}>
          <Lines icon={ServerOff} tone="danger" title={t("replaced.title")}
            lines={hasLocal ? [t("replaced.line"), t("replaced.next"), t("replaced.unsent")] : [t("replaced.line"), t("replaced.next")]} />
          {hasLocal && <Button variant="primary" touch={touch} className={styles.submit} data-help="setup-open" onClick={() => { window.location.href = "/login/"; }}>
            {t("open_app")}</Button>}
          <StartAgain t={t} language={language} s={s} touch={touch} />
        </div>
      </Reveal>
      {!s.againOpen && s.status?.signOut && <SignOut t={t} language={language} s={s} touch={touch} />}
    </>
  );
}

/** TRYING HYBRID AGAIN: one tap opens it (it erases this PC); the owner's username and password; when changes never reached
 *  the cloud, how many, Show list (the login, then the list) and Start anyway. Split from the stage by a hairline. */
function StartAgain({ t, language, s, touch }: P) {
  const unsent = s.status?.startAgain?.unsent ?? 0;
  return (
    <div className={styles.again}>
      <Reveal show={!s.againOpen}>
        <Button touch={touch} className={styles.submit} data-help="setup-start-again" onClick={s.openAgain}>{t("again_pc.button")}</Button>
      </Reveal>
      <Reveal show={s.againOpen}>
        <form className={styles.form} noValidate onSubmit={(e) => { e.preventDefault(); void s.startAgain(unsent > 0); }}>
          <p className={styles.hint}>{t("again_pc.line")}</p>
          <Input label={t("username")} autoComplete="username" autoCapitalize="none" spellCheck={false} dir="ltr" touch={touch}
            value={s.username} onChange={(e) => s.setUsername(e.target.value)} />
          <Input label={t("password")} type="password" autoComplete="current-password" dir="ltr" touch={touch}
            value={s.password} onChange={(e) => s.setPassword(e.target.value)} />
          <Reveal show={unsent > 0}>
            <div className={styles.warn} role="alert">
              <p className={styles.line}>{t("again_pc.unsent", { n: formatNumber(unsent, language) })}</p>
              <p className={styles.line}><b>{t("again_pc.erases")}</b></p>
              <Button touch={touch} data-help="setup-unsent-list" onClick={() => { window.location.href = "/login/"; }}>{t("again_pc.list")}</Button>
            </div>
          </Reveal>
          <Problem t={t} error={s.error} minutes={s.blockedMinutes} />
          <Button type="submit" variant="danger" touch className={styles.submit} loading={s.busy} data-help="setup-again-go">
            {t(unsent > 0 ? "again_pc.anyway" : "again_pc.go")}</Button>
        </form>
      </Reveal>
    </div>
  );
}

/** Signing this PC out of its business: wipes this PC (database, photos, certificate) and leaves it unpaired.
 *  Owner username/password required unless the business is already closed (on the PC itself). */
function SignOut({ t, language, s, touch }: P) {
  const so = s.status?.signOut;
  if (!so) return null;
  const unsent = so.unsent ?? 0;
  return (
    <div className={styles.again}>
      <Reveal show={!s.signOutOpen}>
        <Button touch={touch} className={styles.submit} data-help="setup-sign-out" onClick={s.openSignOut}>{t("signout_pc.button")}</Button>
      </Reveal>
      <Reveal show={s.signOutOpen}>
        <form className={styles.form} noValidate onSubmit={(e) => { e.preventDefault(); void s.signOutPc(unsent > 0); }}>
          <p className={styles.hint}>{t(so.needsLogin ? "signout_pc.line" : "signout_pc.line_closed")}</p>
          {so.hybrid && <div className={styles.warn} role="alert"><p className={styles.line}>{t("signout_pc.hybrid")}</p></div>}
          {so.needsLogin && (
            <>
              <Input label={t("username")} autoComplete="username" autoCapitalize="none" spellCheck={false} dir="ltr" touch={touch}
                value={s.username} onChange={(e) => s.setUsername(e.target.value)} />
              <Input label={t("password")} type="password" autoComplete="current-password" dir="ltr" touch={touch}
                value={s.password} onChange={(e) => s.setPassword(e.target.value)} />
            </>
          )}
          <Reveal show={unsent > 0}>
            <div className={styles.warn} role="alert">
              <p className={styles.line}>{t("again_pc.unsent", { n: formatNumber(unsent, language) })}</p>
              <p className={styles.line}><b>{t("signout_pc.erases")}</b></p>
              {!so.hybrid && <Button touch={touch} data-help="setup-unsent-list" onClick={() => { window.location.href = "/login/"; }}>{t("again_pc.list")}</Button>}
            </div>
          </Reveal>
          <Problem t={t} error={s.error} minutes={s.blockedMinutes} />
          <div className={styles.actions}>
            <Button touch={touch} data-help="obvious" disabled={s.busy} onClick={s.closeSignOut}>{t("signout_pc.cancel")}</Button>
            <Button type="submit" variant="danger" touch={touch} loading={s.busy} data-help="setup-sign-out-go">
              {t(unsent > 0 ? "signout_pc.anyway" : "signout_pc.go")}</Button>
          </div>
        </form>
      </Reveal>
    </div>
  );
}

/** Approved, while the business works on the cloud: this PC prints and passes the tablets' requests on to the cloud (cloud
 *  mode with a shop PC), so staff open the app here; switching to the shop PC makes it work without internet too. A PC whose
 *  business moved back to the cloud is the same, but holds an old copy: it is started again before it can switch. */
function Approved({ t, language, s, touch }: P) {
  const again = !!s.status?.startAgain;
  return (
    <>
      {/* the Start again or Sign out form, or what went wrong with it, needs the room: these lines slide away meanwhile */}
      <Reveal show={!s.signOutOpen && (!again || (!s.againOpen && !s.status?.problem))}>
        <div className={again ? styles.asideShorter : undefined}>
          <Lines icon={ShieldCheck} tone="ok" title={t("approved.title")} lines={[t("approved.line")]} more={[t("approved.cloud"), t(again ? "approved.again" : "approved.next")]}
            aside={(s.status?.network?.cards.length ?? 0) > 1} showMore={!networkOpen(s)} moreShort={!again} />
        </div>
      </Reveal>
      <Reveal show={!s.signOutOpen}>
        <div className={styles.actions}>
          {/* the PC hears of the switch by itself; this asks at once when it did not (owner, 2026-12-02). Not on a PC that must
              start again first: it cannot switch yet */}
          {!again && <Button touch={touch} data-help="setup-check" loading={s.busy} onClick={() => void s.check()}>{t("check")}</Button>}
          <Button variant="primary" touch={touch} data-help="setup-open" onClick={() => { window.location.href = "/login/"; }}>{t("open_app")}</Button>
        </div>
      </Reveal>
      {!again && !s.signOutOpen && <Reveal show={s.notYet && !s.status?.problem}><p className={styles.hint} role="status">{t("check.not_yet")}</p></Reveal>}
      {!again && !s.signOutOpen && <Problem t={t} error={s.error} />}
      <Reveal show={!s.signOutOpen && (!again || !s.againOpen)}><Network t={t} s={s} touch={touch} /></Reveal>
      {!again && !s.signOutOpen && <AppAddress t={t} s={s} />}
      {again && !s.signOutOpen && <StartAgain t={t} language={language} s={s} touch={touch} />}
      {!s.againOpen && s.status?.signOut && <SignOut t={t} language={language} s={s} touch={touch} />}
    </>
  );
}

/** The network card tablets reach this PC on, shown only when it has several (Windows' Linux tools, VirtualBox, a VPN add
 *  hidden ones); the recommended one leads to the router. Asked: the cards to pick from; chosen: one line with Change, so
 *  the card stays short. Choosing needs the owner, except at the PC itself. */
/** The network question or its cards are open (several cards, none chosen, Change tapped, or a failed choice shown). */
function networkOpen(s: SetupState): boolean {
  const n = s.status?.network;
  return !!n && n.cards.length > 1 && (n.ask || s.netOpen || !!s.netError || !n.cards.some((c) => c.name === n.chosen));
}

function Network({ t, s, touch }: { t: T; s: SetupState; touch: boolean }) {
  const n = s.status?.network;
  const show = !!n && n.cards.length > 1;
  const using = n?.cards.find((c) => c.name === n.chosen);
  const picking = !!n && (n.ask || s.netOpen || !using);
  const mustLogIn = s.netError === "network.error.LOGIN_AGAIN";   // the cards wait until someone logs in: Log in takes their place
  return (
    <Reveal show={show}>
      {show && n && <div className={styles.again}>
        {/* one box: the question, or what went wrong when choosing (in its place, so the card stays short) */}
        <Reveal show={n.ask || !!s.netError}>
          <m.div key={s.netError ?? "ask"} initial={{ opacity: 0 }} animate={{ opacity: 1 }} transition={{ duration: 0.2 }}>
            {s.netError
              ? <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{t(s.netError)}</p>
              : <div className={styles.warn}><p className={styles.line}>{t("network.ask")}</p></div>}
          </m.div>
        </Reveal>
        <Reveal show={!picking}>
          {using && <div className={styles.netRow}>
            <p className={styles.netUsing}>{t("network.using", { name: using.name, address: using.address })}</p>
            <Button touch={touch} data-help="setup-network-change" onClick={s.openNetwork}>{t("network.change")}</Button>
          </div>}
        </Reveal>
        <Reveal show={picking && !mustLogIn}>
          {/* with the question or an error in the box above, its words say what the cards are for: the label is for screen readers */}
          <Choice label={t("network.label")} hideLabel={n.ask || !!s.netError} value={n.chosen ?? ""} touch={touch} data-help="setup-network"
            options={n.cards.map((c) => ({ id: c.name, label: c.name === n.recommended
              ? t("network.card_recommended", { name: c.name, address: c.address }) : t("network.card", { name: c.name, address: c.address }) }))}
            onPick={(c) => { if (!s.netBusy) void s.chooseNetwork(c); }} />
        </Reveal>
        <Reveal show={mustLogIn}>
          <Button touch={touch} className={styles.submit} data-help="setup-network-login"
            onClick={() => { window.location.href = "/login/?next=%2Fsetup%2F"; }}>{t("network.login")}</Button>
        </Reveal>
      </div>}
    </Reveal>
  );
}

/** Ready: staff log in on this PC. The photos follow the tables (IMAGE SYNC RULE): while some still move, a bar for each
 *  direction under Open the app, since the business already works. */
function Ready({ t, language, s, touch }: { t: T; language: Language; s: SetupState; touch: boolean }) {
  const ph = s.status?.photos ? photoBar(s.status.photos) : null;
  return (
    <>
      <Reveal show={!s.signOutOpen}>
        <div className={styles.stage}>
          <Lines icon={CircleCheck} tone="ok" title={t("ready.title")} lines={[t("ready.line")]} aside={(s.status?.network?.cards.length ?? 0) > 1} />
          <Button variant="primary" touch={touch} className={styles.submit} data-help="setup-open" onClick={() => { window.location.href = "/login/"; }}>
            {t("open_app")}</Button>
          <Network t={t} s={s} touch={touch} />
          <Reveal show={!!ph}>
            {ph && <div className={styles.again}>
              <ProgressBar label={t("photos.title")} done={ph.done} total={ph.total}
                detail={t(`photos.${ph.kind}`, { done: formatNumber(ph.done, language), total: formatNumber(ph.total, language) })} />
            </div>}
          </Reveal>
          <AppAddress t={t} s={s} />
        </div>
      </Reveal>
      {s.status?.signOut && <SignOut t={t} language={language} s={s} touch={touch} />}
    </>
  );
}

/** The address staff open on their tablets, with its QR code, following the internet (owner, 2026-12-05): the secure name
 *  while it can be found (the app installs and gets push only there), the PC's number on the Wi-Fi while emergency mode is
 *  open, since the name cannot be found then; the announced .local name under it, for whoever types. A cloud business's PC
 *  has no emergency mode: always the name. Two Reveals, so the switch slides, never pops. Hidden while a network is being
 *  chosen, since the name and the number may be the wrong card's until then. */
function AppAddress({ t, s }: { t: T; s: SetupState }) {
  const a = appAddress(s.status), quiet = !networkOpen(s);
  const one = (down: boolean) => {
    const show = quiet && !!a && a.down === down;
    const android = !down && s.androidApp && !s.status?.photos;
    return (
      <Reveal show={show}>
        {show && a && <div className={`${styles.again} ${styles.door}`}>
          <div className={styles.doorText}>
            <p className={styles.hint}>{t(down ? "app_address.down" : "app_address.up")}</p>
            {/* a narrow phone breaks the link after its "//", never inside a word ("fasolya.co m") */}
            <p className={styles.address}><b><bdi dir="ltr">{a.shown.slice(0, a.shown.indexOf("//") + 2)}<wbr />{a.shown.slice(a.shown.indexOf("//") + 2)}</bdi></b>{a.also && <span><bdi dir="ltr">{a.also}</bdi></span>}</p>
            {/* the same code leads an Android tablet to its own app: one line, not a second code nobody knows which to scan. While
                photos still move it waits: their bar needs the room on a short screen */}
            <Reveal show={android}>{android && <p className={styles.hint}>{t("app_address.android")}</p>}</Reveal>
          </div>
          <div className={styles.qr}><QrCode text={a.link} label={t(down ? "app_address.qr_down" : "app_address.qr_up")} size={160} /></div>
        </div>}
      </Reveal>
    );
  };
  return <>{one(false)}{one(true)}</>;
}

function Failed({ t, code, onRetry, touch }: { t: T; code: string; onRetry: () => void; touch: boolean }) {
  return (
    <div className={styles.lines} role="alert">
      <span className={`${styles.stageIcon} ${styles.danger}`}><Icon icon={TriangleAlert} /></span>
      <p className={styles.line}>{t(code)}</p>
      {code === "error.LOGIN_AGAIN" && <Button variant="primary" touch={touch} className={styles.submit} data-help="obvious"
        onClick={() => { window.location.href = "/login/?next=%2Fsetup%2F"; }}>{t("network.login")}</Button>}
      {retryHelps(code) && <Button touch={touch} className={styles.submit} data-help="retry" onClick={onRetry}>{t("retry")}</Button>}
    </div>
  );
}

/** The answer when something fails: it opens smoothly, and closes the same way. */
function Problem({ t, error, minutes = 0 }: { t: T; error: string | null; minutes?: number }) {
  const text = error === "error.LOGIN_BLOCKED" && minutes ? t("error.LOGIN_BLOCKED_FOR", { n: minutes }) : error ? t(error) : "";
  return (
    <Reveal show={!!error} gap={12}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{text}</p>
    </Reveal>
  );
}
