"use client";
// apps/customer/app/customer-shell.tsx — the frame of every customer page, exactly as designed in
// parked/apple-design/customer.html ("Fresh", owner 2026-11-27): never the staff side menu (CLAUDE.md section 0, parked/).
//   Phone: one row with the large title (or Back, when opened from another page, with the title under it) and the
//   page's buttons (scan, the bell, the "?" last), one line under the title, the page's own tools, the page scrolling inside itself, the page's floating bar,
//   and a floating tab bar with the four tabs (Places, Orders, History, Account; Account shows the customer's photo).
//   A detail (your order, a chat, a visit) opens over the page on the phone, with Back to the page.
//   Tablet, as iPadOS draws it: a top bar (Fasolya, the four tabs floating in a pill, the page's tools, scan, the bell,
//   the customer's picture, the "?" last), the page below it across the whole width, and the detail as a floating card
//   beside it.
//   Large screen, as a Mac app (owner, 2026-11-29): the sidebar, a slim toolbar and the detail as an inspector (MacShell).
// The page never scrolls; only its lists and the detail's lines scroll inside themselves (FITS THE SCREEN). Changing page slides the
// new one in (NOTHING POPS IN). Pages give their words, help and parts; this file decides where they sit.
import { createContext, type ReactNode } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { AnimatePresence, m } from "motion/react";
import { ChevronLeft, ChevronRight, ChevronsLeft, ChevronsRight, Clock, Download, House, ShoppingBag, UserRound, type LucideIcon } from "lucide-react";
import { useStored } from "@fasolya/ui/stored";
import { AppLogo } from "@fasolya/ui/components/AppLogo";
import { Icon } from "@fasolya/ui/components/Icon";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import type { PageHelp } from "@fasolya/ui/help";
import type { LayoutClass } from "@fasolya/ui/layout-class";
import { duration, easing } from "@fasolya/ui/motion";
import { NewVersionNotice, OfflineStrap } from "@fasolya/ui/components/AppStatus";
import { InstallBanner } from "@fasolya/ui/components/InstallGuide";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { useInstall } from "@fasolya/ui/install-state";
import { useSession } from "./session.tsx";
import { Avatar } from "./avatar.tsx";
import styles from "./customer-shell.module.css";
import frame from "./frame.module.css";

export type T = (key: string, vars?: Record<string, string | number>) => string;

/** The four tabs, in this order (CLAUDE.md section 0, parked/: Places, Orders, History, Account). */
export const TABS: { href: string; key: string; icon: LucideIcon }[] = [
  { href: "/", key: "tab.places", icon: House },
  { href: "/orders", key: "tab.orders", icon: ShoppingBag },
  { href: "/orders/history", key: "tab.history", icon: Clock },
  { href: "/account", key: "tab.account", icon: UserRound },
];

/** Which tab a path belongs to: a place's own pages belong to Places. */
export function tabOf(path: string): string {
  const p = path.replace(/\/+$/, "") || "/";
  if (p === "/orders/history" || p.startsWith("/orders/history/")) return "/orders/history";
  if (p === "/orders" || p.startsWith("/orders/")) return "/orders";
  if (p === "/account" || p.startsWith("/account/")) return "/account";
  return "/";
}

export type ShellProps = {
  t: T;
  rtl: boolean;
  layout: LayoutClass;
  help: PageHelp;
  title: string;
  subtitle: string;
  /** Opened from another page: Back above the title, on the buttons' row (phone), or before it (large screens). */
  back?: { label: string; onBack: () => void };
  /** Right after the large title (a place's pin star, beside its name). */
  titleAfter?: ReactNode;
  /** Large screens: the page's tools in the top bar (the search). */
  tools?: ReactNode;
  /** Phone: the page's tools under its title (search, filters, how you order). */
  phoneTools?: ReactNode;
  /** Large screens: what sits under the page's heading, above its body (filters, a place's band). */
  top?: ReactNode;
  /** Large screens: the page's band replaces its heading (a place shows its own name in its band). */
  noHeading?: boolean;
  /** The detail: a card beside the page on large screens; on the phone it opens over the page when phoneDetail is set. */
  detail?: ReactNode;
  phoneDetail?: { title: string; onBack: () => void } | null;
  /** Phone: the page's floating bar above the tab bar ("View order"). */
  phoneBar?: ReactNode;
  /** No install banner on this page (a place's page, owner 2026-12-20: only the place and its menu); Install stays in
   *  the top bar and the sidebar, and the banner shows on the next page. */
  noInstallBanner?: boolean;
  /** A visitor not signed in (a place's page, owner 2026-12-20): only Fasolya's name and icon, the page's buttons (Sign in)
   *  and Install over the page; no sidebar, tabs, Back or "?", which do nothing for someone who cannot sign in to them. */
  visitor?: boolean;
  /** The scan and bell buttons (frame.tsx), before the "?". */
  buttons?: ReactNode;
  /** The page's own key for the slide-in when its content changes (a tab of the table page). */
  contentKey?: string;
  children: ReactNode;
};

/** The open page's title, for the windows the frame opens (Scan): their header line says where you are (CLEAR HEADERS),
 *  as designed ("Places", "Riva", "Table 5"). */
export const PageTitle = createContext("");

/** The lines under the top bar: the install banner, once the customer has opened a place ([slug].logic.ts remembers it),
 *  never on the first screen they land on (CLAUDE.md section 6, Install guide; "Not now" hides it for 30 days on this
 *  device); and "New version ready" with Refresh when go.fasolya.com serves a newer build than the one running (CLAUDE.md
 *  section 2, Releases and updates: it never refreshes by itself, so an order being typed is never lost). */
function Notices({ banner = true }: { banner?: boolean }) {
  const [opened] = useStored(OPENED_PLACE, "0");
  return <><InstallBanner when={banner && opened === "1"} /><NewVersionNotice /></>;
}
/** Remembered on this device after the customer first opens a place (the install banner waits for it). */
export const OPENED_PLACE = "fasolya:opened-place";

export function CustomerShell(p: ShellProps) {
  return <PageTitle.Provider value={p.title}><Shell {...p} /></PageTitle.Provider>;
}

function Shell(p: ShellProps) {
  if (p.visitor) return <VisitorShell p={p} />;
  return <MemberShell p={p} />;
}

/** A visitor's frame on every screen (owner, 2026-12-20: "we don't need the sidebar, but Fasolya's name and icon should be
 *  somewhere"): Fasolya's bar on top (its icon and name, then the page's buttons and Install), the page under it. Why:
 *  Places, Orders, History, Account and the "?" are only for someone signed in; a visitor tapping them was sent to the
 *  login or read help about ordering they cannot do. */
function VisitorShell({ p }: { p: ShellProps }) {
  const install = useInstall();
  const enter = { initial: { opacity: 0, y: 8 }, animate: { opacity: 1, y: 0 }, transition: { duration: duration.base / 1000, ease: easing.out } };
  return (
    <div className={`${styles.cshell} ${styles.vshell}`} data-layout={p.layout}>
      <OfflineStrap />
      <header className={styles.vtop}>
        <span className={styles.cbrand}><i><AppLogo /></i><b>Fasolya</b></span>
        <div className={styles.ctools}>
          {p.buttons}
          <AnimatePresence initial={false}>
            {install?.available && <m.button key="install" type="button" className={frame.tool} data-help="install" aria-label={p.t("install")} title={p.t("install")}
              initial={{ opacity: 0, scale: 0.8 }} animate={{ opacity: 1, scale: 1 }} exit={{ opacity: 0, scale: 0.8 }}
              onClick={(e) => install.open(e.currentTarget.getBoundingClientRect())}><Icon icon={Download} size={20} /></m.button>}
          </AnimatePresence>
        </div>
      </header>
      <Notices banner={!p.noInstallBanner} />
      <div className={styles.cmain}>
        <section className={styles.cpage}>
          {p.top}
          <m.main className={styles.body} {...enter}>{p.children}</m.main>
        </section>
      </div>
    </div>
  );
}

function MemberShell({ p }: { p: ShellProps }) {
  const path = usePathname();
  const on = tabOf(path);
  const { session, photoUrl } = useSession();
  const install = useInstall();
  // Install app beside the "?" on the phone and the tablet, as the large screen's sidebar has it (owner, 2026-12-20), while
  // the app is not installed; it fades in and out like the bell
  const installButton = (
    <AnimatePresence initial={false}>
      {install?.available && <m.button key="install" type="button" className={frame.tool} data-help="install" aria-label={p.t("install")} title={p.t("install")}
        initial={{ opacity: 0, scale: 0.8 }} animate={{ opacity: 1, scale: 1 }} exit={{ opacity: 0, scale: 0.8 }}
        onClick={(e) => install.open(e.currentTarget.getBoundingClientRect())}><Icon icon={Download} size={20} /></m.button>}
    </AnimatePresence>
  );
  const enter = { initial: { opacity: 0, y: 8 }, animate: { opacity: 1, y: 0 }, transition: { duration: duration.base / 1000, ease: easing.out } };
  const key = `${path}|${p.contentKey ?? ""}|${p.phoneDetail ? "detail" : ""}`;
  const help = <HelpButton help={p.help} t={p.t} rtl={p.rtl} className={frame.help} />;   // the "?" as designed: orange, like scan and the bell

  if (p.layout === "phone") {
    const det = p.phoneDetail && p.detail;
    const BackIcon = p.rtl ? ChevronRight : ChevronLeft;
    const back = det ? { label: p.title, onBack: p.phoneDetail!.onBack } : p.back;
    const heading = <h1 className={`${styles.lt} ${back && !det && p.titleAfter ? styles.ltAfter : ""}`}>{det ? p.phoneDetail!.title : p.title}{!det && p.titleAfter}</h1>;
    return (
      <div className={`${styles.pshell} ${det ? styles.pdet : ""}`} data-layout="phone">
        <OfflineStrap />   {/* no internet: one line on top, the page moves down under it */}
        <header className={styles.ptop}>
          {/* no Back: the large title sits on the buttons' row, so no empty row is left above it (owner, 2026-12-08) */}
          <div className={styles.nb}>
            {back ? <button type="button" className={styles.bk} onClick={back.onBack} data-help="back"><Icon icon={BackIcon} size={22} /><span className={styles.bkText}>{back.label}</span></button> : heading}
            <span className={styles.nbt}>{p.buttons}{installButton}{help}</span>
          </div>
          {back && heading}
          {!det && <p className={styles.psub}>{p.subtitle}</p>}
          {!det && p.phoneTools && <div className={styles.ptools}>{p.phoneTools}</div>}
        </header>
        <Notices banner={!p.noInstallBanner} />
        <m.main key={key} className={`${styles.body} ${det ? styles.detailIn : ""}`} {...enter}>{det ? p.detail : p.children}</m.main>
        {!det && p.phoneBar}
        <nav className={styles.tabs} aria-label={p.t("tabs")}>
          {TABS.map((tb) => (
            <Link key={tb.href} href={tb.href} className={`${styles.tab} ${on === tb.href ? styles.on : ""}`} data-help="tabs"
              aria-current={on === tb.href ? "page" : undefined}>
              {tb.href === "/account" && session?.profile && session.profile.photoChoice !== "none" ? <Avatar profile={session.profile} url={photoUrl} size="tab" /> : <Icon icon={tb.icon} size={25} />}
              <span>{p.t(tb.key)}</span>
            </Link>
          ))}
        </nav>
      </div>
    );
  }

  const BackIcon = p.rtl ? ChevronRight : ChevronLeft;
  if (p.layout === "desktop") return <MacShell p={p} on={on} help={help} enter={enter} contentKey={key} />;
  return (
    <div className={styles.cshell} data-layout={p.layout}>
      <OfflineStrap />
      <header className={styles.ctop}>
        <Link href="/" className={styles.cbrand} data-help="brand"><i><AppLogo /></i><b>Fasolya</b></Link>
        <nav className={styles.ctabs} aria-label={p.t("tabs")}>
          {TABS.map((tb) => (
            <Link key={tb.href} href={tb.href} className={on === tb.href ? styles.on : ""} data-help="tabs" aria-current={on === tb.href ? "page" : undefined}>
              {p.t(tb.key)}
            </Link>
          ))}
        </nav>
        <div className={styles.ctools}>
          {p.tools}{p.buttons}
          {installButton}
          {session?.profile && <Link href="/account" className={styles.avMe} data-help="tabs" aria-label={p.t("tab.account")}><Avatar profile={session.profile} url={photoUrl} /></Link>}
          {help}
        </div>
      </header>
      <Notices banner={!p.noInstallBanner} />
      <div className={styles.cmain}>
        <section className={styles.cpage}>
          <div className={`${styles.chead} ${p.noHeading ? styles.chNo : ""}`}>
            {p.back && <button type="button" className={styles.cback} onClick={p.back.onBack} data-help="back"><Icon icon={BackIcon} size={16} />{p.back.label}</button>}
            {!p.noHeading && <><h1>{p.title}{p.titleAfter}</h1><p>{p.subtitle}</p></>}
          </div>
          {p.top}
          <m.main key={key} className={styles.body} {...enter}>{p.children}</m.main>
        </section>
        {/* the detail comes and goes with the page's state (a place's order once a dish is in it): it slides, never pops */}
        <AnimatePresence initial={false}>{p.detail && <m.aside key={`${key}|d`} className={styles.cdetail} {...enter} exit={{ opacity: 0, y: 8 }}>{p.detail}</m.aside>}</AnimatePresence>
      </div>
    </div>
  );
}

/** The large screen as a Mac app (owner, 2026-11-29: "as if it was designed by Apple", the Mac sidebar chosen): the
 *  sidebar with Fasolya, the four sections and the customer at its foot (Fasolya's row collapses it to icons, remembered
 *  on this device); a toolbar over the content (Back, the page's title and its line, the page's tools, scan, the bell, the "?" last); the page
 *  under it, and the detail as an inspector at the end, split off by a hairline, as Mac apps do.
 *  Its three groups (Fasolya, the sections, the foot) are split by hairlines, the open section is a solid orange row
 *  (owner, 2026-12-20: the light tint was hard to see in dark), and the foot holds "Install app" above the customer while
 *  the app is not installed (CLAUDE.md section 6, Install guide: always in the menu). */
function MacShell({ p, on, help, enter, contentKey }: { p: ShellProps; on: string; help: ReactNode; enter: object; contentKey: string }) {
  const { session, photoUrl } = useSession();
  const [side, storeSide] = useStored("fasolya:customer-sidebar", "open");
  const rail = side === "closed";
  const BackIcon = p.rtl ? ChevronRight : ChevronLeft;
  // the double chevrons point where the sidebar goes: towards its edge to collapse, away from it to expand
  const Toggle = rail === p.rtl ? ChevronsLeft : ChevronsRight;
  const toggleWords = p.t(rail ? "expand_sidebar" : "collapse_sidebar");
  const move = { duration: duration.base / 1000, ease: easing.inOut };
  const me = session?.profile;
  const install = useInstall();
  return (
    <div className={styles.mshell} data-layout="desktop">
      <m.aside layout transition={move} className={`${styles.side} ${rail ? styles.rail : ""}`}>
        {/* Fasolya's row collapses and opens the sidebar, as the staff app's initials do (owner, 2026-12-20: a separate
            icon or a written row confused people or took room); its chevrons say which way, on the rail a small round one */}
        <button type="button" className={styles.sbrand} data-help="sidebar" aria-expanded={!rail} aria-label={toggleWords} title={toggleWords}
          onClick={() => storeSide(rail ? "open" : "closed")}>
          <i><AppLogo /></i>{!rail && <b>Fasolya</b>}<span className={styles.stoggle}><Icon icon={Toggle} size={rail ? 12 : 16} /></span>
        </button>
        <nav className={styles.snav} aria-label={p.t("tabs")}>
          {TABS.map((tb) => (
            <Link key={tb.href} href={tb.href} className={on === tb.href ? styles.on : ""} data-help="tabs" title={rail ? p.t(tb.key) : undefined}
              aria-current={on === tb.href ? "page" : undefined}><Icon icon={tb.icon} size={18} />{!rail && <span>{p.t(tb.key)}</span>}</Link>
          ))}
        </nav>
        <div className={styles.sfoot}>
          <Reveal show={!!install?.available} className={styles.sactsWrap}>
            <div className={styles.sacts}>
              <button type="button" className={styles.sinstall} data-help="install" title={rail ? p.t("install") : undefined} aria-label={p.t("install")}
                onClick={(e) => install?.open(e.currentTarget.getBoundingClientRect())}><Icon icon={Download} size={18} />{!rail && <span>{p.t("install")}</span>}</button>
            </div>
          </Reveal>
        {me && <Link href="/account" className={styles.sme} data-help="tabs" title={rail ? me.name || p.t("tab.account") : undefined} aria-label={p.t("tab.account")}>
          {/* a Face ID account may have no name yet (PASSKEY SIGN-UP RULE): its nickname, else "Account", never a blank */}
          <Avatar profile={me} url={photoUrl} />{!rail && <span className={styles.smeText}><b>{me.name || me.nickname || p.t("tab.account")}</b><em><bdi dir="ltr">{me.email}</bdi></em></span>}
        </Link>}
        </div>
      </m.aside>
      <div className={styles.mmain}>
        <OfflineStrap />   {/* across the content, beside the sidebar */}
        <header className={styles.mbar}>
          {p.back && <button type="button" className={styles.mback} onClick={p.back.onBack} data-help="back"><Icon icon={BackIcon} size={18} />{p.back.label}</button>}
          {/* the title on the same row as scan, the bell and the "?" (owner, 2026-12-20: a row of its own under them looked
              misplaced), as the staff app's top bar holds its title */}
          {!p.noHeading && <div className={styles.mhead}><h1>{p.title}{p.titleAfter}</h1><p>{p.subtitle}</p></div>}
          <span className={styles.mgap} />
          <div className={styles.mtools}>{p.tools}{p.buttons}{help}</div>
        </header>
        <Notices banner={!p.noInstallBanner} />
        <div className={styles.mbody}>
          <section className={`${styles.cpage} ${styles.mpage}`}>
            {p.top}
            <m.main key={contentKey} className={styles.body} {...enter}>{p.children}</m.main>
          </section>
          <AnimatePresence initial={false}>{p.detail && <m.aside key={`${contentKey}|d`} className={styles.insp} {...enter} exit={{ opacity: 0, y: 8 }}>{p.detail}</m.aside>}</AnimatePresence>
        </div>
      </div>
    </div>
  );
}
