"use client";
// shared/ui/components/AppShell.tsx — the shell around every signed-in page, in the look "Apple-like + Blanc menu"
// (owner, 2026-11-27; ui-instructions.txt section 2). Desktop: Blanc's white side menu (the business's initials, the
// pages, the user card) and the page: a slim top bar (title, what the page is for, the page's own tools, the "?" at its
// end) over the page's parts, edge to edge. Tablet: the same; upright, the side menu narrows to a rail of icons with
// their names. Phone: one row with the business's initials, the large title (or Back, with the title under it), the
// page's buttons and the "?", then the page, its main action in a floating bar, and a frosted tab bar whose chosen tab
// sits on an orange pill.
// Moving between pages (ui-instructions.txt section 6, Page changes): the active item's highlight slides to the new
// item; the page's content fades and moves 12px away, and the new one comes in from 12px, overlapping by 50ms; mirrored
// in right-to-left. The top bar stays put (only its words change), so the "?" never moves with an animation.
// On every size the shell is exactly the screen's height: the page never scrolls, its parts and the side menu scroll
// inside themselves, and the side menu collapses to its icons, remembered on the device (CLAUDE.md section 6, FITS THE
// SCREEN, SCROLLS INSIDE, COLLAPSES TO FOCUS).
import { Reveal } from "./Reveal.tsx";
import { Fragment, useEffect, useLayoutEffect, useRef, useState, useSyncExternalStore, type MouseEvent, type ReactNode } from "react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { m } from "motion/react";
import { Download, Menu, LogOut, PanelLeftClose, PanelLeftOpen, PanelRightClose, PanelRightOpen, type LucideIcon, MoreHorizontal, UserRound,
  ChevronsUpDown, ChevronsLeft, ChevronsRight } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { fitsOneLine } from "../top-bar.ts";
import { Modal } from "./Modal.tsx";
import { MonogramBadge, initials } from "./MonogramBadge.tsx";
import { AppearanceCard } from "./AppearanceCard.tsx";
import { ViewOnlyProvider } from "../view-only.ts";
import { useLayoutClass, useViewport } from "../useLayoutClass.ts";
import { useLanguage } from "../language.tsx";
import { LANGUAGES } from "../i18n.ts";
import { duration, easing } from "../motion.ts";
import { reduceMotionNow } from "../reduce-motion.tsx";
import { useStored } from "../stored.ts";
import { installHelp, shellWindows, sidebarHelp, signOutHelp } from "../help.ts";
import { useInstall } from "../install-state.tsx";
import { InstallBanner, InstallWindow } from "./InstallGuide.tsx";
import { NewVersionNotice } from "./AppStatus.tsx";
import { PushSwitch, type PushSwitchProps } from "./PushSwitch.tsx";
import styles from "./AppShell.module.css";

// where the side menu was scrolled, kept for this tab, so each page's new menu opens where the last one was left
const MENU_SCROLL = "menu-scroll";

// group: the section title the item sits under (a new title starts where the group changes); count: how many wait there
export type NavItem = { href: string; label: string; icon: LucideIcon; active?: boolean; group?: string; count?: number };

/** Who is signed in, and how to sign out: the user card at the bottom of the side menu on every signed-in page. */
export type Account = { label: string; detail?: ReactNode; onSignOut: () => void; signOutLabel: string };

export type AppShellProps = Props;
type Props = {
  account?: Account;          // signed-in pages: the person and Log out
  notifications?: PushSwitchProps;   // "Notifications on this device", in the user card's window (the app's own push hook)
  businessName: string;
  businessDetail?: string;    // under the business's name in the side menu: its kind ("Restaurant")
  badge?: ReactNode;          // in place of the business's initials: an app that serves no one business (the admin app)
                              // shows Fasolya's own mark there
  nav: NavItem[];
  title: string;              // the page's title (the top bar; the phone's large title)
  subtitle: string;           // one line: what the page is for (CLEAR HEADERS), under the title
  t: (key: string) => string;
  headerActions?: ReactNode;  // the HelpButton: always the last thing in the top bar (CLAUDE.md section 7)
  band?: ReactNode;           // the page's own tools in the top bar: a filter (segmented switch), sections, search
  bandEnd?: boolean;          // the tools sit at the top bar's end, beside the "?", as the playground's Floor, Kitchen and
                              // Bill have them (parked/apple-design/); otherwise right after the title
  back?: ReactNode;           // a Back button before the title on a large screen and a tablet (the Bill, opened from the
                              // Floor, as designed); on the phone it keeps the badge's row and the large title goes under it
  phoneActions?: ReactNode;   // the page's main actions, in the floating bar above the tab bar on phones
  width?: "reading" | "full"; // reading pages center at 896px; working pages use the full width
  focus?: boolean;            // a tablet hides the side menu so the work gets the whole width (the Kitchen, as in the
                              // playground); the top bar's menu button shows it again
  children: ReactNode;
};

export function AppShell({ businessName, businessDetail, badge, nav, title, subtitle, t, headerActions, band, bandEnd = false, back, phoneActions, width = "full", focus = false, account, notifications, children }: Props) {
  const layout = useLayoutClass();
  const { w: vw, h: vh } = useViewport();
  const portrait = vh > vw;
  const [menuOpen, setMenuOpen] = useState(false);   // the phone's More, or the rail's menu
  const [youOpen, setYouOpen] = useState(false);     // the user card's window: look, language, Log out
  const [focusMenu, setFocusMenu] = useState(false); // a focus page on a tablet: the side menu shown for now
  const hidden = focus && layout === "tablet" && !focusMenu;
  const rtl = LANGUAGES[useLanguage().language].dir === "rtl";
  const away = rtl ? 12 : -12;   // "back" in the reading direction
  // the side menu starts open, as in parked/apple-design/ (a tablet held sideways included); the user's choice wins, and
  // a tablet held upright (or narrower than 900px / shorter than 500px in landscape) shows the rail so split views fit
  const [sidebar, storeSidebar] = useStored("fasolya:sidebar", "open");
  const router = useRouter();
  const pathname = usePathname();
  const [leaving, setLeaving] = useState(false);
  const safety = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => () => clearTimeout(safety.current), []);
  // raise phone toasts above the floating action bar whenever a phone page renders one
  useEffect(() => {
    if (layout !== "phone" || !phoneActions) return;
    document.documentElement.style.setProperty("--toast-bottom", "148px");
    return () => { document.documentElement.style.removeProperty("--toast-bottom"); };
  }, [layout, phoneActions]);
  // the page list scrolls inside the menu when there are many pages. Every page draws its own shell, so a click builds a
  // new menu: it opens exactly where the last one was left, before it is drawn, and never scrolls by itself (owner,
  // 2026-12-13: "just keep things still"; it used to jump to centre the clicked row, so the person lost their place).
  // Only a menu with nothing remembered (the app just opened on a lower page) brings a hidden open row into view.
  const navRef = useRef<HTMLElement>(null);
  useLayoutEffect(() => {
    const list = navRef.current;
    if (!list) return;
    let kept: string | null = null;
    try { kept = sessionStorage.getItem(MENU_SCROLL); } catch { /* restricted storage */ }
    if (kept !== null) list.scrollTop = Number(kept) || 0;
    else {
      const row = list.querySelector('[aria-current="page"]');
      if (row && row.getBoundingClientRect().bottom > list.getBoundingClientRect().bottom - 32) row.scrollIntoView({ block: "center" });
    }
    const keep = () => { try { sessionStorage.setItem(MENU_SCROLL, String(list.scrollTop)); } catch { /* restricted storage */ } };
    keep();
    list.addEventListener("scroll", keep, { passive: true });
    return () => list.removeEventListener("scroll", keep);
  }, [layout, hidden]);
  // more pages below the menu's edge: its bottom fades, so the owner knows to scroll (2026-12-11: on a 1366x768 laptop
  // the menu ended at Staff, and Reports, Change history, Printers and Settings were hidden with nothing to say so)
  useEffect(() => {
    const nav = navRef.current;
    if (!nav || typeof ResizeObserver === "undefined") return;
    const look = () => { nav.dataset.more = String(nav.scrollTop + nav.clientHeight < nav.scrollHeight - 2); };
    look();
    nav.addEventListener("scroll", look, { passive: true });
    const watch = new ResizeObserver(look);
    watch.observe(nav);
    for (const k of nav.children) watch.observe(k);
    return () => { nav.removeEventListener("scroll", look); watch.disconnect(); };
  }, [layout, hidden]);

  // When the top bar's parts do not fit on one line, the page's tools take a row of their own under the title, so the
  // "?" stays the last thing on the title's line (HELP AT THE END OF THE TOP BAR; owner, 2026-12-06). Why: wrapping
  // freely dropped the "?" alone under the title on the Floor at 1280 and on an upright tablet. While on their own row,
  // the tools' own width is measured again at every change, so they go back on one line as soon as they fit again (a
  // wider window, a shorter language, a count that got shorter).
  const barRef = useRef<HTMLElement>(null);
  const [toolsRow, setToolsRow] = useState(false);
  useEffect(() => {
    const bar = barRef.current;
    if (!bar || typeof ResizeObserver === "undefined") return;
    const check = () => {
      const css = getComputedStyle(bar), gap = parseFloat(css.columnGap) || 0;
      const parts = ([...bar.children] as HTMLElement[]).filter((k) => !k.classList.contains(styles.spacer) && k.offsetWidth > 0);
      if (!toolsRow) {
        const mids = parts.map((k) => k.offsetTop + k.offsetHeight / 2);
        const toolsEl = parts.find((k) => k.classList.contains(styles.tools));
        if (Math.max(...mids) - Math.min(...mids) > 4 || (toolsEl && toolsEl.offsetHeight > 52)) setToolsRow(true);
        return;
      }
      // the width one line would need: each part as wide as its content (heading uses its children's natural widths since
      // heading expands to fill the title line when toolsRow is active), tools as wide as their unwrapped contents
      const intrinsic = (el: HTMLElement): number => {
        const cs = getComputedStyle(el);
        if ((cs.display === "flex" || cs.display === "inline-flex") && cs.flexWrap === "wrap" && el.children.length > 1) {
          const g = parseFloat(cs.columnGap) || 0;
          const pad = (parseFloat(cs.paddingInlineStart) || 0) + (parseFloat(cs.paddingInlineEnd) || 0);
          return ([...el.children] as HTMLElement[]).reduce((n, c) => n + intrinsic(c), 0) + g * (el.children.length - 1) + pad;
        }
        return Math.max(el.offsetWidth, el.scrollWidth);
      };
      const width = (k: HTMLElement) => (k.classList.contains(styles.tools)
        ? ([...k.children] as HTMLElement[]).reduce((n, c) => n + intrinsic(c), 0) + (parseFloat(getComputedStyle(k).columnGap) || 0) * Math.max(0, k.children.length - 1)
        : k.classList.contains(styles.heading)
          ? Math.max(0, ...([...k.children] as HTMLElement[]).map((c) => c.offsetWidth))
          : k.offsetWidth);
      const items = ([...bar.children] as HTMLElement[]).filter((k) => getComputedStyle(k).display !== "none").length;   // the spacer too
      if (fitsOneLine(parts.map(width), items, gap, parseFloat(css.paddingInlineStart) + parseFloat(css.paddingInlineEnd), bar.clientWidth)) setToolsRow(false);
    };
    check();
    const watch = new ResizeObserver(check);
    watch.observe(bar);
    for (const k of bar.children) { watch.observe(k); for (const c of k.children) watch.observe(c); }
    return () => watch.disconnect();
  }, [toolsRow, band, layout, hidden]);

  // a click on another page's link: the page starts leaving, and the next one is asked for 50ms before it is gone
  const go = (e: MouseEvent<HTMLAnchorElement>, href: string) => {
    setMenuOpen(false);
    if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button !== 0 || href === pathname || reduceMotionNow()) return;
    e.preventDefault();
    setLeaving(true);
    setTimeout(() => router.push(href), duration.fast - 50);
    // if the page does not change (offline, same page), show it again instead of leaving it faded out
    safety.current = setTimeout(() => setLeaving(false), 1500);
  };
  // each page with its icon in a small square; the chosen one tinted orange, its square solid orange (Blanc's menu)
  // `inSheet`: the list inside More (and the rail's menu) is not a scroller of its own, so a swipe on it scrolls the
  // whole window; in the side menu it scrolls by itself (AppShell.test.ts)
  const links = (compact: boolean, inSheet = false) => (
    // layoutScroll: the side menu scrolls by itself, so the sliding highlight must count its scroll, or on a lower item
    // (Business and below) it starts from where that item would sit unscrolled and slides in from the top
    <m.nav ref={inSheet ? undefined : navRef} layoutScroll={!inSheet} className={inSheet ? `${styles.nav} ${styles.navSheet}` : styles.nav} aria-label={businessName}>
      {nav.map((n, i) => (
        <Fragment key={`${n.href}|${n.label}`}>
        {/* the section's small title where a new group starts (not on the narrow rail) */}
        {!compact && n.group && n.group !== nav[i - 1]?.group && <span className={styles.group}>{n.group}</span>}
        <Link href={n.href} className={[styles.link, n.active && styles.active].filter(Boolean).join(" ")}
          aria-current={n.active ? "page" : undefined} title={compact ? n.label : undefined} onClick={(e) => go(e, n.href)}>
          {n.active && <m.span key={rtl ? "rtl" : "ltr"} layoutId={`nav-active-${compact ? "rail" : "list"}-${rtl ? "rtl" : "ltr"}`} className={styles.indicator}
            transition={{ duration: duration.base / 1000, ease: easing.inOut }} aria-hidden />}
          {/* the upright tablet's rail shows each page's name under its icon, so no icon has to be guessed; a menu the
              person collapsed shows the icons only (the name stays for screen readers and as the hover title) */}
          <span className={styles.linkInside}>
            <span className={styles.linkIcon}><Icon icon={n.icon} /></span>
            {compact ? <span className={styles.railLabel}>{n.label}</span> : <span className={styles.linkLabel}>{n.label}</span>}
            {n.count ? <span className={compact ? styles.railCount : styles.count}>{n.count}</span> : null}
          </span>
        </Link>
        </Fragment>
      ))}
    </m.nav>
  );
  // "Install app": always in the menu while this device has not installed the app (CLAUDE.md section 6, Install guide);
  // it opens the one install window, in an app that has the install provider
  const inst = useInstall();
  const installRow = (compact: boolean) => inst?.available ? (
    <button type="button" className={`${styles.link} ${styles.installRow}`} data-help={installHelp.id} title={compact ? t("install.menu") : undefined}
      onClick={(e) => { setMenuOpen(false); inst.open(e.currentTarget.getBoundingClientRect()); }}>
      <span className={styles.linkInside}><span className={styles.linkIcon}><Icon icon={Download} /></span>
        {compact ? <span className={styles.railLabel}>{t("install.menu")}</span> : <span className={styles.linkLabel}>{t("install.menu")}</span>}</span>
    </button>
  ) : null;
  // the install window, drawn once by the shell on every signed-in page; the banner and "New version ready" are slim lines
  // under the top bar that push the page down, so they never cover a button
  const installParts = inst ? <InstallWindow /> : null;
  const notices = <>{inst && <InstallBanner />}<NewVersionNotice /></>;
  // the user card: who is signed in; tapped, the window with the look, the language and Log out (STRICT SCREEN RULES 9)
  const youLabel = account?.label ?? t("appearance");
  const youCard = (compact: boolean) => (
    <button type="button" className={[styles.you, compact && styles.youCompact].filter(Boolean).join(" ")} data-help={signOutHelp.id}
      aria-haspopup="dialog" aria-expanded={youOpen} aria-label={youLabel} title={compact ? youLabel : undefined} onClick={() => setYouOpen(true)}>
      <span className={styles.avatar} aria-hidden>{account ? initials(account.label) || <Icon icon={UserRound} /> : <Icon icon={UserRound} />}</span>
      {!compact && <><span className={styles.youText}><span className={styles.youLabel}>{youLabel}</span>
        {account?.detail && <span className={styles.youDetail}>{account.detail}</span>}</span>
        <span className={styles.youMore} aria-hidden><Icon icon={ChevronsUpDown} size={16} /></span></>}
    </button>
  );
  // the look, the language and Log out are the person's own: they work on a view-only screen too
  const prefs = (
    <ViewOnlyProvider value={false}>
      <AppearanceCard t={t} />
      {notifications && <PushSwitch {...notifications} />}
      {account && (
        <button type="button" className={styles.signOut} onClick={account.onSignOut}>
          <Icon icon={LogOut} size={16} flip />{account.signOutLabel}
        </button>
      )}
    </ViewOnlyProvider>
  );
  const youWindow = (
    <Modal open={youOpen} onClose={() => setYouOpen(false)} title={youLabel} icon={UserRound} context={t("you.context")} closeLabel={t("close")}
      help={{ of: shellWindows.windows.you, t }}>
      <div className={styles.prefs}>{prefs}</div>
    </Modal>
  );
  const menu = (
    <Modal open={menuOpen} onClose={() => setMenuOpen(false)} title={businessName} icon={Menu} context={t("menu.context")}
      closeLabel={t("close")} help={{ of: shellWindows.windows.menu, t }}>
      {links(false, true)}
      {installRow(false)}
      <div className={styles.prefs}>{prefs}</div>
    </Modal>
  );
  // the page's content: only this moves when the page changes; the top bar above it stays put
  const content = (
    <m.div className={[styles.content, width === "reading" && styles.reading].filter(Boolean).join(" ")}
      initial={{ opacity: 0, x: -away }}
      animate={leaving ? { opacity: 0, x: away, transition: { duration: duration.fast / 1000, ease: easing.in } }
        : { opacity: 1, x: 0, transition: { duration: duration.base / 1000, ease: easing.out } }}>
      {children}
    </m.div>
  );

  if (layout === "phone") {
    // the first four pages in the tab bar, under the thumb; the rest, the look and Log out behind More
    const tabs = nav.slice(0, 4);
    const moreCount = nav.slice(4).reduce((sum, n) => sum + (n.count ?? 0), 0);
    return (
      <div className={`${styles.shell} ${styles.phone} ${styles.fit}`} data-layout={layout}>
        <header className={styles.phoneHead}>
          {/* the large title on the badge's row, so no empty row sits above it (owner, 2026-12-08); a page opened from
              another keeps its Back on that row and the title under it, as the customer app does (the Bill's "Table 15"
              broke onto two lines beside Floor, Print, QR and "?") */}
          <div className={styles.phoneRow}>{badge ?? <MonogramBadge name={businessName} />}
            {back ? <>{back}<span className={styles.spacer} /></> : <h1 className={styles.largeTitle}>{title}</h1>}{headerActions}</div>
          {back && <h1 className={styles.largeTitle}>{title}</h1>}
          <p className={styles.subtitle}>{subtitle}</p>
          {band && <div className={styles.phoneTools}>{band}</div>}
        </header>
        {notices}
        <main className={styles.phoneMain}>{content}</main>
        {/* slides away when the page has no action to offer (a bill that could not be read: 2026-12-10), never at once */}
        <Reveal show={!!phoneActions} className={styles.actionBarSlot}><div className={styles.actionBar}>{phoneActions}</div></Reveal>
        <nav className={styles.tabBar} aria-label={businessName}>
          {tabs.map((n) => (
            <Link key={`${n.href}|${n.label}`} href={n.href} className={[styles.tab, n.active && styles.tabActive].filter(Boolean).join(" ")}
              aria-current={n.active ? "page" : undefined} onClick={(e) => go(e, n.href)}>
              <span className={styles.tabIcon}><Icon icon={n.icon} />{n.count ? <span className={styles.tabCount}>{n.count}</span> : null}</span><span>{n.label}</span>
            </Link>
          ))}
          <button type="button" className={styles.tab} aria-expanded={menuOpen} onClick={() => setMenuOpen(true)}>
            <span className={styles.tabIcon}><Icon icon={MoreHorizontal} />{moreCount > 0 ? <span className={styles.tabCount}>{moreCount}</span> : null}</span><span>{t("more")}</span>
          </button>
        </nav>
        {menu}
        {installParts}
      </div>
    );
  }

  // a tablet held upright (or narrow/short in landscape) always shows the rail so split views keep room; elsewhere the user chooses
  const forced = layout === "tablet" && (portrait || vw < 1024 || vh < 500);
  const rail = forced || sidebar === "closed";
  // the chevrons point the way the menu will move: toward the edge to collapse, away from it to open
  const Toggle = (rail !== rtl) ? ChevronsRight : ChevronsLeft;
  const brandInside = <>
    {badge ?? <MonogramBadge name={businessName} />}
    {!rail && <span className={styles.brandText}><span className={styles.brandName}>{businessName}</span>
      {businessDetail && <span className={styles.brandDetail}>{businessDetail}</span>}</span>}
  </>;
  const move = { duration: duration.base / 1000, ease: easing.inOut };
  return (
    <div className={`${styles.shell} ${styles.fit}`} data-layout={layout}>
      {!hidden && <m.aside layout transition={move} className={[styles.sidebar, rail && styles.rail, rail && !forced && styles.iconsOnly].filter(Boolean).join(" ")}>
        <m.div layout="position" transition={move} className={styles.sideInner}>
          {/* the business's initials collapse and open the menu (owner, 2026-12-20: a separate icon in the top bar was
              not obvious); its chevrons say which way. An upright tablet's rail cannot open, so there it is not a button */}
          {forced ? <div className={styles.brand}>{brandInside}</div> : (
            <button type="button" className={`${styles.brand} ${styles.brandButton}`} data-help={sidebarHelp.id} aria-expanded={!rail}
              aria-label={t(rail ? "expand_sidebar" : "collapse_sidebar")} title={t(rail ? "expand_sidebar" : "collapse_sidebar")}
              onClick={() => storeSidebar(rail ? "open" : "closed")}>
              {brandInside}<span className={styles.brandToggle}><Icon icon={Toggle} size={rail ? 12 : 16} /></span>
            </button>
          )}
          {links(rail)}
          <div className={styles.bottom}>{installRow(rail)}{youCard(rail)}</div>
        </m.div>
      </m.aside>}
      <main className={styles.main} data-tools-row={toolsRow ? "" : undefined}>
        {/* the slim top bar: the title and what the page is for, the page's tools, the "?" last (a tablet's focus page
            also opens its hidden menu here, since no initials are on screen then) */}
        <header ref={barRef} className={styles.topBar}>
          {focus && layout === "tablet" ? (
            <button type="button" className={styles.iconButton} data-help={sidebarHelp.id} aria-expanded={!hidden}
              aria-label={t(hidden ? "expand_sidebar" : "collapse_sidebar")} title={t(hidden ? "expand_sidebar" : "collapse_sidebar")}
              onClick={() => setFocusMenu((v) => !v)}><Icon icon={hidden ? (rtl ? PanelRightOpen : PanelLeftOpen) : (rtl ? PanelRightClose : PanelLeftClose)} /></button>
          ) : null}
          {back}
          <div className={styles.heading}>
            <h1 className={styles.title}>{title}</h1>
            <p className={styles.subtitle}>{subtitle}</p>
          </div>
          {band && !bandEnd && <div className={`${styles.tools} ${toolsRow ? styles.toolsRow : ""}`}>{band}</div>}
          <span className={styles.spacer} />
          {band && bandEnd && <div className={`${styles.tools} ${toolsRow ? styles.toolsRow : ""}`}>{band}</div>}
          {headerActions}
        </header>
        {notices}
        {content}
      </main>
      {youWindow}
      {installParts}
    </div>
  );
}
