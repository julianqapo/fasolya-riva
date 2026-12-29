// apps/website/app/restaurant/restaurant.sections.tsx — the parts of fasolya.com's restaurant page, which the three views
// arrange each for its own screen: the top bar (Fasolya, the four parts, theme and language, Start free, the "?"), Home,
// Features (the list beside the open feature), the two apps, the price, and the windows (theme and language; privacy; the
// shop computer's download; a feature on the phone). Props in, callbacks out; no data access.
"use client";
import type { ReactNode } from "react";
import { AnimatePresence, m } from "motion/react";
import {
  ArrowUpRight, CalendarCheck, Download, HardDrive, Monitor, TriangleAlert, Cpu, ChartColumn, Check, ChefHat, CloudUpload, Coins, EyeOff, Gift, Globe, HandCoins, Handshake, House,
  KeyRound, Languages, Mail, MessageCircleHeart, MonitorSmartphone, Printer, QrCode, ShieldCheck, ShoppingBag, Smartphone,
  Sparkles, Store, Tablet, Tag, TrendingUp, Truck, Users, WifiOff, type LucideIcon,
} from "lucide-react";
import { AppLogo } from "@fasolya/ui/components/AppLogo";
import { Button } from "@fasolya/ui/components/Button";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import { Icon } from "@fasolya/ui/components/Icon";
import { Modal } from "@fasolya/ui/components/Modal";
import { PreferencesBar } from "@fasolya/ui/components/PreferencesBar";
import { formatMoney, LANGUAGES, type Language } from "@fasolya/ui/i18n";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Loading, Skeleton } from "@fasolya/ui/components/Skeleton";
import { duration, easing } from "@fasolya/ui/motion";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { FEATURE_GROUPS, FREE_LINES, GROUPS, LINKS, MONTHLY_USD, PAID_LINES, SECTIONS, type Feature, type PageState, type Section } from "./restaurant.logic.ts";
import { restaurantHelp, } from "./restaurant.help.ts";
import styles from "./restaurant.module.css";

export type T = (key: string, vars?: Record<string, string | number>) => string;
export type ViewProps = { t: T; rtl: boolean; lang: Language; s: PageState };

export const SECTION_ICON: Record<Section, LucideIcon> = { home: House, features: Sparkles, apps: Smartphone, price: Tag };
const FEATURE_ICON: Record<Feature, LucideIcon> = {
  kitchen: Printer, offline: WifiOff, bookings: CalendarCheck, staff: Users, languages: Languages,
  profit: TrendingUp, currency: Coins, suppliers: Truck, debts: HandCoins, reports: ChartColumn,
  online: ShoppingBag, table: QrCode, meet: MessageCircleHeart, gift: Gift, supply: Handshake,
  backup: CloudUpload, history: ShieldCheck, remote: MonitorSmartphone,
};
const host = (url: string) => url.replace(/^https:\/\//, "");
const usd = (dollars: number, lang: Language) => formatMoney(dollars, "USD", lang);

/** Fasolya's logo and name: the brand of every business type. */
export function Brand({ t }: { t: T }) {
  return <span className={styles.brand}><i><AppLogo /></i><span><b>{t("brand")}</b><small>{t("brand.line")}</small></span></span>;
}

/** The four parts as Apple's pill of tabs (large screens); the chosen one solid orange. */
export function SectionTabs({ t, s }: { t: T; s: PageState }) {
  return (
    <nav className={styles.tabs} aria-label={t("help.section.title")}>
      {SECTIONS.map((x) => (
        <button key={x} type="button" data-help="section" aria-current={s.section === x ? "page" : undefined}
          className={s.section === x ? styles.on : undefined} onClick={() => s.show(x)}>
          <Icon icon={SECTION_ICON[x]} size={16} />{t(`section.${x}`)}
        </button>
      ))}
    </nav>
  );
}

/** The phone's floating tab bar, the chosen tab in orange. */
export function PhoneTabs({ t, s }: { t: T; s: PageState }) {
  return (
    <nav className={styles.phoneTabs} aria-label={t("help.section.title")}>
      {SECTIONS.map((x) => (
        <button key={x} type="button" data-help="section" aria-current={s.section === x ? "page" : undefined}
          className={s.section === x ? styles.on : undefined} onClick={() => s.show(x)}>
          <Icon icon={SECTION_ICON[x]} size={22} /><span>{t(`section.${x}`)}</span>
        </button>
      ))}
    </nav>
  );
}

/** The theme-and-language button: the language's own name beside a globe (CHOICES EVERYWHERE, REMEMBERED). */
export function ChoicesButton({ t, lang, s, compact = false }: { t: T; lang: Language; s: PageState; compact?: boolean }) {
  return (
    <button type="button" className={styles.choices} data-help="choices" aria-label={t("choices")} onClick={s.openChoices}>
      <Icon icon={Globe} size={18} />{!compact && <span>{LANGUAGES[lang].name}</span>}
    </button>
  );
}

/** A link to one of the apps looks like a button, as wide as its words (STRICT SCREEN RULES 17); each link is written
 *  out with its own data-help, so the help check sees it. */
const linkClass = (primary: boolean, touch = false) => [styles.link, primary && styles.primary, touch && styles.touch].filter(Boolean).join(" ");
const LinkBody = ({ children }: { children: ReactNode }) => <><span>{children}</span><Icon icon={ArrowUpRight} size={16} /></>;

export function StartLink({ t, touch }: { t: T; touch?: boolean }) {
  return <a href={LINKS.staff} data-help="start" className={linkClass(true, touch)}><LinkBody>{t("start")}</LinkBody></a>;
}

/** Opens the Download window: in the top bar, seen from every part (owner, 2026-12-21; it was hidden under Price); on the
 *  phone, whose bar has no room for it, beside Start free on Home. */
export function DownloadButton({ t, s, touch, label = "download" }: { t: T; s: PageState; touch?: boolean; label?: string }) {
  return (
    <button type="button" data-help="download" className={linkClass(false, touch)} onClick={s.openDownload}>
      <Icon icon={Download} size={16} />{t(label)}
    </button>
  );
}

export function Help({ t, rtl }: { t: T; rtl: boolean }) {
  return <HelpButton help={restaurantHelp} t={t} rtl={rtl} className={styles.help} />;
}

/** The part on screen: switching slides and fades (nothing pops in: STRICT SCREEN RULES 8), mirrored in right-to-left. */
export function SectionSwitch({ s, rtl, children }: { s: PageState; rtl: boolean; children: ReactNode }) {
  const reduce = useReduceMotion();
  const dx = reduce ? 0 : rtl ? -12 : 12;
  return (
    <AnimatePresence mode="wait" initial={false}>
      <m.div key={s.section} className={styles.switch} initial={{ opacity: 0, x: dx }} animate={{ opacity: 1, x: 0 }}
        exit={{ opacity: 0, x: -dx }} transition={{ duration: duration.base / 1000, ease: easing.out }}>
        {children}
      </m.div>
    </AnimatePresence>
  );
}

/** Home: what Fasolya is, the three promises, Start free; beside it, what makes it more than an app (people meet at the
 *  table; businesses reach each other, coming soon), the two apps in one line each and what comes next. */
export function Home({ t, s, touch = false, phone = false }: { t: T; s: PageState; touch?: boolean; phone?: boolean }) {
  return (
    <div className={styles.home}>
      <section className={styles.hero}>
        {/* the phone's large title already says it */}
        {!phone && <span className={styles.kicker}><Icon icon={ChefHat} size={16} />{t("hero.kicker")}</span>}
        {!phone && <h1 className={styles.heroTitle}>{t("hero.title")}</h1>}
        {/* on the phone it is the large title's line (section.home.sub); there it used to say "First month free. No card. No
            password." right above the three chips saying the same (2026-12-11) */}
        {!phone && <p className={styles.heroLine}>{t("hero.line")}</p>}
        <ul className={styles.facts}>
          <li><Icon icon={Sparkles} size={16} />{t("fact.free")}</li>
          {/* a check, not an X: an X read as an error or a close button beside a benefit (2026-12-11) */}
          <li><Icon icon={Check} size={16} />{t("fact.card")}</li>
          <li><Icon icon={Mail} size={16} />{t("fact.password")}</li>
        </ul>
        <div className={styles.actions}>
          <StartLink t={t} touch={touch} />
          <button type="button" className={`${styles.link} ${touch ? styles.touch : ""}`} data-help="see-features" onClick={() => s.show("features")}>
            {t("see_features")}
          </button>
          {phone && <DownloadButton t={t} s={s} touch={touch} />}
        </div>
        {!phone && <PrivacyLink t={t} s={s} />}
      </section>
      <aside className={styles.side}>
        <div className={styles.card}>
          <h2 className={styles.cardTitle}><Icon icon={Sparkles} size={18} />{t("more.title")}</h2>
          <p className={styles.row}><b><Icon icon={MessageCircleHeart} size={16} />{t("more.meet")}</b>
            <span>{t("more.meet.1")}</span><span>{t("more.meet.2")}</span></p>
          <p className={styles.row}><b><Icon icon={Handshake} size={16} />{t("more.supply")}<small className={styles.tag}>{t("soon.title")}</small></b>
            <span>{t("more.supply.1")}</span></p>
        </div>
        <div className={`${styles.card} ${styles.appsCard}`}>
          <h2 className={styles.cardTitle}><Icon icon={Smartphone} size={18} />{t("two_apps")}</h2>
          <p className={styles.row}><b>{host(LINKS.staff)}</b><span>{t("apps.staff.for")}</span></p>
          <p className={styles.row}><b>{host(LINKS.customer)}</b><span>{t("apps.customer.for")}</span></p>
        </div>
        <div className={styles.card}>
          <h2 className={styles.cardTitle}><Icon icon={Store} size={18} />{t("soon.title")}</h2>
          <p className={styles.soonLine}>{t("soon.line")}</p>
          <ul className={styles.chips}>
            {["hotel", "retailer", "clinic", "more"].map((k) => <li key={k}>{t(`soon.${k}`)}</li>)}
          </ul>
        </div>
      </aside>
      {/* on the phone the fine print closes the part, under the cards; on larger screens it sits under Start free */}
      {phone && <PrivacyLink t={t} s={s} />}
    </div>
  );
}

/** The way to the privacy window: fine print, so it never competes with Start free. */
function PrivacyLink({ t, s }: { t: T; s: PageState }) {
  return (
    <button type="button" className={styles.fine} data-help="privacy" onClick={s.openPrivacy}>
      <Icon icon={ShieldCheck} size={14} />{t("privacy")}
    </button>
  );
}

/** What fasolya.com keeps and counts, in three short groups, one fact per line (NO WALLS OF TEXT): the site itself, the
 *  visitor counts (Google Analytics, analytics.ts), and the visitor's own choice. Only what is true of the website. */
function PrivacyDetail({ t }: { t: T }) {
  const lines = (group: string, count: number) => (
    <ul className={styles.lines}>
      {Array.from({ length: count }, (_, i) => <li key={i}><Icon icon={Check} size={16} />{t(`privacy.${group}.${i + 1}`)}</li>)}
    </ul>
  );
  return (
    <div className={styles.privacy}>
      <section><h3>{t("privacy.site")}</h3>{lines("site", 4)}</section>
      <section><h3>{t("privacy.count")}</h3>{lines("count", 4)}</section>
      <section>
        <h3>{t("privacy.choice")}</h3>
        <ul className={styles.lines}>
          <li><Icon icon={EyeOff} size={16} />
            <a href="https://tools.google.com/dlpage/gaoptout" target="_blank" rel="noopener noreferrer" data-help="obvious">{t("privacy.optout")}</a></li>
          <li><Icon icon={Mail} size={16} /><span>{t("privacy.mail")} <a href="mailto:support@fasolya.com" data-help="obvious">support@fasolya.com</a></span></li>
        </ul>
      </section>
    </div>
  );
}

const PLATFORM_ICON = { "win32-x64": Monitor, "linux-x64": HardDrive, "linux-arm64": Cpu } as const;
const megabytes = (bytes: number, lang: Language) => new Intl.NumberFormat(lang === "ku" ? "ckb" : lang, { maximumFractionDigits: 0 }).format(bytes / 1_000_000);

const USE_ICON = [Printer, WifiOff, CloudUpload];

/** What the shop computer app is for, in three short bullets (owner, 2026-12-21: people must know what they are about to
 *  download; a business that stays on the cloud needs the same app to print), its installers: one row per system with its link, then what the computer needs and what comes after
 *  installing; last, the Android app for the shop's tablets once one is published (owner, 2026-12-22). While the list loads, the rows' shapes; when it cannot be read, why, in its own words (CLEAR ERRORS). */
function DownloadDetail({ t, lang, s, touch }: { t: T; lang: Language; s: PageState; touch: boolean }) {
  const placeholder = <div className={styles.downloads}>{[0, 1, 2].map((i) => <Skeleton key={i} height={52} radius={12} />)}</div>;
  return (
    <div className={styles.window}>
      <section>
        <h3>{t("download.use")}</h3>
        <ul className={styles.lines}>
          {USE_ICON.map((icon, i) => <li key={i}><Icon icon={icon} size={16} />{t(`download.use.${i + 1}`)}</li>)}
        </ul>
      </section>
      <section>
        <h3>{s.installers ? t("download.version", { version: s.installers.version }) : t("download")}</h3>
        {s.downloadProblem
          ? <div className={styles.problemBox}>
              <p className={styles.problem} role="alert"><Icon icon={TriangleAlert} size={16} />{t(`download.problem.${s.downloadProblem}`)}</p>
              {s.downloadProblem === "offline" && <Button touch={touch} data-help="obvious" onClick={s.retryDownload}>{t("try_again")}</Button>}
            </div>
          : <Loading loading={!s.installers} label={t("download.loading")} placeholder={placeholder}>
              <ul className={styles.downloads}>
                {s.installers?.files.map((f) => (
                  <li key={f.platform}>
                    <span className={styles.featureIcon}><Icon icon={PLATFORM_ICON[f.platform]} size={18} /></span>
                    <span className={styles.downloadText}><b>{t(`download.${f.platform}`)}</b>
                      <small>{t("download.size", { mb: megabytes(f.size, lang) })}</small></span>
                    <a href={f.href} download data-help="obvious" className={linkClass(false, touch)}><Icon icon={Download} size={16} />{t("download.get")}</a>
                  </li>
                ))}
              </ul>
            </Loading>}
      </section>
      <section>
        <h3>{t("download.needs")}</h3>
        {/* owner, 2026-12-25: safety rule so owners never put a privileged account on the shop PC setup */}
        <p className={styles.note}><Icon icon={ShieldCheck} size={16} />{t("download.needs.safety")}</p>
        <ul className={styles.lines}>
          {[1, 2, 3, 4].map((n) => <li key={n}><Icon icon={Check} size={16} />{t(`download.needs.${n}`)}</li>)}
        </ul>
      </section>
      <Reveal show={!!s.android}>{s.android && (
        <section>
          <h3>{t("download.android")}</h3>
          <ul className={styles.downloads}>
            <li>
              <span className={styles.featureIcon}><Icon icon={Tablet} size={18} /></span>
              <span className={styles.downloadText}><b>{t("download.android.name")}</b><small>{t("download.android.line")}</small></span>
              <a href={s.android.href} download data-help="obvious" className={linkClass(false, touch)}><Icon icon={Download} size={16} />{t("download.get")}</a>
            </li>
          </ul>
          <ul className={styles.lines}>
            {[1, 2, 3].map((n) => <li key={n}><Icon icon={Check} size={16} />{t(`download.android.how.${n}`)}</li>)}
          </ul>
        </section>)}
      </Reveal>
    </div>
  );
}

/** One feature row: its icon, its name and one line; the open one raised. */
function FeatureRow({ t, f, s, chosen }: { t: T; f: Feature; s: PageState; chosen: boolean }) {
  return (
    <button type="button" className={`${styles.featureRow} ${chosen ? styles.chosen : ""}`} data-help="feature"
      aria-pressed={chosen} onClick={() => s.pick(f)}>
      <span className={styles.featureIcon}><Icon icon={FEATURE_ICON[f]} size={18} /></span>
      <span className={styles.featureText}><b>{t(`feature.${f}.title`)}</b><small>{t(`feature.${f}.line`)}</small></span>
    </button>
  );
}

/** The four groups as Apple's segmented switch, the chosen one solid orange. */
function GroupSwitch({ t, s }: { t: T; s: PageState }) {
  return (
    <div className={styles.groups} role="tablist" aria-label={t("help.feature-group.title")}>
      {GROUPS.map((g) => (
        <button key={g} type="button" role="tab" data-help="feature-group" aria-selected={s.group === g}
          className={s.group === g ? styles.on : undefined} onClick={() => s.showGroup(g)}>{t(`group.${g}`)}</button>
      ))}
    </div>
  );
}

/** The chosen group's features under the group switch; changing group slides the new list in. */
export function FeatureList({ t, s, showChosen = true }: { t: T; s: PageState; showChosen?: boolean }) {
  const reduce = useReduceMotion();
  return (
    <div className={styles.featureColumn}>
      <GroupSwitch t={t} s={s} />
      <AnimatePresence mode="wait" initial={false}>
        <m.div key={s.group} className={styles.featureList} role="list" initial={{ opacity: 0, y: reduce ? 0 : 8 }}
          animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: reduce ? 0 : -8 }} transition={{ duration: duration.fast / 1000, ease: easing.out }}>
          {FEATURE_GROUPS[s.group].map((f) => <FeatureRow key={f} t={t} f={f} s={s} chosen={showChosen && s.feature === f} />)}
        </m.div>
      </AnimatePresence>
    </div>
  );
}

/** The open feature: its icon and name, three short lines, and the one line to remember, set apart (NO WALLS OF TEXT). */
export function FeatureDetail({ t, f }: { t: T; f: Feature }) {
  return (
    <article className={styles.detail}>
      <span className={styles.detailIcon}><Icon icon={FEATURE_ICON[f]} size={28} /></span>
      <h2 className={styles.detailTitle}>{t(`feature.${f}.title`)}</h2>
      <ul className={styles.lines}>
        {[1, 2, 3].map((n) => <li key={n}><Icon icon={Check} size={16} />{t(`feature.${f}.${n}`)}</li>)}
      </ul>
      <p className={styles.note}><Icon icon={Sparkles} size={16} />{t(`feature.${f}.note`)}</p>
    </article>
  );
}

/** Features on a large screen and a tablet: the list beside the open feature, which glides in when another is picked. */
export function Features({ t, s }: { t: T; s: PageState }) {
  const reduce = useReduceMotion();
  return (
    <div className={styles.features}>
      <FeatureList t={t} s={s} />
      <div className={styles.detailCard}>
        <AnimatePresence mode="wait" initial={false}>
          <m.div key={s.feature} initial={{ opacity: 0, y: reduce ? 0 : 10 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: reduce ? 0 : -10 }}
            transition={{ duration: duration.base / 1000, ease: easing.out }}>
            <FeatureDetail t={t} f={s.feature} />
          </m.div>
        </AnimatePresence>
      </div>
    </div>
  );
}

/** One of the two apps: its address, who it is for, what it does in short lines, and the link to open it. The restaurant's
 *  also has its version for the shop computer (owner, 2026-12-21). */
function AppCard({ t, s, which, icon, lines, touch }: { t: T; s: PageState; which: "staff" | "customer"; icon: LucideIcon; lines: number; touch: boolean }) {
  return (
    <section className={styles.appCard}>
      <header className={styles.appHead}>
        <span className={styles.featureIcon}><Icon icon={icon} size={20} /></span>
        <div><h2>{host(LINKS[which])}</h2><p>{t(`apps.${which}.for`)}</p></div>
      </header>
      <ul className={styles.lines}>
        {Array.from({ length: lines }, (_, i) => <li key={i}><Icon icon={Check} size={16} />{t(`apps.${which}.${i + 1}`)}</li>)}
      </ul>
      <div className={styles.cardEnd}>
        {which === "staff" && <DownloadButton t={t} s={s} touch={touch} label="download.title" />}
        {which === "staff"
          ? <a href={LINKS.staff} data-help="staff-app" className={linkClass(true, touch)}><LinkBody>{t("apps.staff.open")}</LinkBody></a>
          : <a href={LINKS.customer} data-help="customer-app" className={linkClass(false, touch)}><LinkBody>{t("apps.customer.open")}</LinkBody></a>}
      </div>
    </section>
  );
}

/** The two apps side by side (one above the other on the phone), and how a restaurant starts, in three steps. */
export function Apps({ t, s, touch = false }: { t: T; s: PageState; touch?: boolean }) {
  return (
    <div className={styles.apps}>
      <ol className={styles.steps}>
        {[[Mail, 1], [KeyRound, 2], [QrCode, 3]].map(([icon, n]) => (
          <li key={n as number}><span className={styles.stepNo}>{n as number}</span><Icon icon={icon as LucideIcon} size={16} />{t(`apps.step.${n}`)}</li>
        ))}
      </ol>
      <div className={styles.appCards}>
        <AppCard t={t} s={s} which="staff" icon={ChefHat} lines={4} touch={touch} />
        <AppCard t={t} s={s} which="customer" icon={Smartphone} lines={4} touch={touch} />
      </div>
    </div>
  );
}

/** Free (on the shop computer) beside the subscription (everything, $15 a month, the first month free). */
export function Price({ t, lang, touch = false }: { t: T; lang: Language; touch?: boolean }) {
  const plan = (kind: "free" | "paid", amount: number, lines: number) => (
    <section className={`${styles.plan} ${kind === "paid" ? styles.paid : ""}`}>
      <header className={styles.planHead}>
        <h2>{t(`price.${kind}.title`)}</h2>
        <p className={styles.amount}><b>{usd(amount, lang)}</b><span>{t(`price.${kind}.per`)}</span></p>
        <p className={styles.where}>{t(`price.${kind}.where`)}</p>
      </header>
      <ul className={styles.lines}>
        {Array.from({ length: lines }, (_, i) => <li key={i}><Icon icon={Check} size={16} />{t(`price.${kind}.${i + 1}`)}</li>)}
      </ul>
      {kind === "free"
        ? <p className={styles.missing}>{t("price.free.missing")}</p>
        : <div className={styles.cardEnd}><StartLink t={t} touch={touch} /></div>}
    </section>
  );
  return <div className={styles.plans}>{plan("free", 0, FREE_LINES)}{plan("paid", MONTHLY_USD, PAID_LINES)}</div>;
}

/** The windows of the page: theme and language, privacy, the shop computer's download (every size), and one feature (the
 *  phone, a sheet). */
export function Windows({ t, lang, s, sheet = false, touch = false }: { t: T; lang: Language; s: PageState; sheet?: boolean; touch?: boolean }) {
  return (
    <>
      <Modal help={null} open={s.choicesOpen} onClose={s.closeChoices} title={t("choices")} icon={Globe} context={t("brand")} closeLabel={t("close")}>
        <PreferencesBar t={t} />
      </Modal>
      <Modal help={null} open={s.privacyOpen} onClose={s.closePrivacy} title={t("privacy")} icon={ShieldCheck} context={t("brand")} closeLabel={t("close")}>
        <PrivacyDetail t={t} />
      </Modal>
      <Modal help={null} open={s.downloadOpen} onClose={s.closeDownload} title={t("download.title")} icon={Download} context={t("brand")} closeLabel={t("close")}>
        <DownloadDetail t={t} lang={lang} s={s} touch={touch} />
      </Modal>
      {sheet && (
        <Modal help={null} open={s.featureOpen} onClose={s.closeFeature} title={t(`feature.${s.feature}.title`)} icon={FEATURE_ICON[s.feature]}
          context={t("section.features")} closeLabel={t("close")}>
          <FeatureDetail t={t} f={s.feature} />
        </Modal>
      )}
    </>
  );
}
