"use client";
// shared/ui/components/AppShell.tsx — the shell around every signed-in page, in the bright look (ui-instructions.txt section 2).
// Desktop: the 288px sidebar (monogram, navigation, Appearance card) and the main canvas. Tablet: the same; in
// portrait the sidebar narrows to icons and the menu opens as a sheet. Phone: a top bar with the monogram, the page
// title and a menu button; the page's main actions sit in a bar at the bottom, within thumb reach.
// Moving between pages (section 6, Page changes): the active item's highlight slides to the new item, the old page
// fades and moves 12px away, and the new one comes in from 12px, overlapping by 50ms; mirrored in right-to-left.
// On every size the shell is exactly the screen's height: the page never scrolls, its parts (Panel) and the sidebar
// scroll inside themselves, and the sidebar collapses to its icons to give the page more space, remembered on the
// device (CLAUDE.md section 6, FITS THE SCREEN, SCROLLS INSIDE, COLLAPSES TO FOCUS). On the phone the top bar, the page
// and the action bar share the screen's height.
import { useEffect, useRef, useState, useSyncExternalStore, type MouseEvent, type ReactNode } from "react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { m } from "motion/react";
import { Menu, LayoutGrid, LogOut, PanelLeftClose, PanelLeftOpen, PanelRightClose, PanelRightOpen, type LucideIcon, MoreHorizontal } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { Modal } from "./Modal.tsx";
import { MonogramBadge } from "./MonogramBadge.tsx";
import { AppearanceCard } from "./AppearanceCard.tsx";
import { useLayoutClass } from "../useLayoutClass.ts";
import { useLanguage } from "../language.tsx";
import { LANGUAGES } from "../i18n.ts";
import { duration, easing } from "../motion.ts";
import { reduceMotionNow } from "../reduce-motion.tsx";
import { useStored } from "../stored.ts";
import { sidebarHelp, signOutHelp } from "../help.ts";
import styles from "./AppShell.module.css";

export type NavItem = { href: string; label: string; icon: LucideIcon; active?: boolean };

/** Who is signed in, and how to sign out: shown at the bottom of the menu on every signed-in page. */
export type Account = { label: string; onSignOut: () => void; signOutLabel: string };

export type AppShellProps = Props;
type Props = {
  account?: Account;          // signed-in pages: the person and Log out
  businessName: string;
  nav: NavItem[];
  title: string;              // the page's title (phone top bar, page header)
  subtitle: string;           // one line: what the page is for (CLEAR HEADERS), under the title
  t: (key: string) => string;
  headerActions?: ReactNode;  // e.g. the HelpButton: same place on every page
  band?: ReactNode;           // what sits on the header band under the title: a TileStrip of sections or filters
  phoneActions?: ReactNode;   // the page's main actions, at the bottom on phones
  width?: "reading" | "full"; // reading pages center at 896px; working pages use the full width
  children: ReactNode;
};

const portraitStore = {
  subscribe: (cb: () => void) => { window.addEventListener("resize", cb); return () => window.removeEventListener("resize", cb); },
  get: () => window.innerHeight > window.innerWidth,
};

export function AppShell({ businessName, nav, title, subtitle, t, headerActions, band, phoneActions, width = "full", account, children }: Props) {
  const layout = useLayoutClass();
  const portrait = useSyncExternalStore(portraitStore.subscribe, portraitStore.get, () => false);
  const [menuOpen, setMenuOpen] = useState(false);
  const pageIcon = nav.find((n) => n.active)?.icon ?? LayoutGrid;
  const rtl = LANGUAGES[useLanguage().language].dir === "rtl";
  const away = rtl ? 12 : -12;   // "back" in the reading direction
  // a tablet starts with the sidebar as icons (its screen is narrow), a computer with it open; the user's choice wins
  const [sidebar, storeSidebar] = useStored("fasolya:sidebar", layout === "tablet" ? "closed" : "open");
  const router = useRouter();
  const pathname = usePathname();
  const [leaving, setLeaving] = useState(false);
  const safety = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => () => clearTimeout(safety.current), []);
  // the page list scrolls inside the menu when there are many pages: the open one is always brought into view
  const navRef = useRef<HTMLElement>(null);
  const activeHref = nav.find((n) => n.active)?.href;
  useEffect(() => { navRef.current?.querySelector('[aria-current="page"]')?.scrollIntoView({ block: "nearest" }); }, [activeHref]);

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
  const links = (compact: boolean) => (
    <nav ref={navRef} className={styles.nav} aria-label={businessName}>
      {nav.map((n) => (
        <Link key={`${n.href}|${n.label}`} href={n.href} className={[styles.link, n.active && styles.active].filter(Boolean).join(" ")}
          aria-current={n.active ? "page" : undefined} title={compact ? n.label : undefined} onClick={(e) => go(e, n.href)}>
          {n.active && <m.span layoutId={`nav-active-${compact ? "rail" : "list"}`} className={styles.indicator}
            transition={{ duration: duration.base / 1000, ease: easing.inOut }} aria-hidden />}
          {/* the narrow rail shows each page's name under its icon, so no icon has to be guessed */}
          <span className={styles.linkInside}><Icon icon={n.icon} />{compact ? <span className={styles.railLabel}>{n.label}</span> : n.label}</span>
        </Link>
      ))}
    </nav>
  );
  // the signed-in person and Log out, under the Appearance card (as an icon on the narrow rail)
  const accountRow = (compact: boolean) => account && (
    <div className={[styles.account, compact && styles.accountCompact].filter(Boolean).join(" ")}>
      {!compact && <span className={styles.accountLabel}>{account.label}</span>}
      <button type="button" className={styles.signOut} data-help={signOutHelp.id} onClick={account.onSignOut}
        aria-label={account.signOutLabel} title={account.signOutLabel}>
        <Icon icon={LogOut} />{!compact && account.signOutLabel}
      </button>
    </div>
  );
  const menu = (
    <Modal open={menuOpen} onClose={() => setMenuOpen(false)} title={businessName} icon={Menu} context={t("menu.context")}
      closeLabel={t("close")}>
      {links(false)}
      <div className={styles.bottom}><AppearanceCard t={t} />{account && accountRow(false)}</div>
    </Modal>
  );
  const page = (
    <m.div className={[styles.page, width === "reading" && styles.reading].filter(Boolean).join(" ")}
      initial={{ opacity: 0, x: -away }}
      animate={leaving ? { opacity: 0, x: away, transition: { duration: duration.fast / 1000, ease: easing.in } }
        : { opacity: 1, x: 0, transition: { duration: duration.base / 1000, ease: easing.out } }}>
      {layout !== "phone" && (
        // the page's header band (the bright look, 2026-11-27): a solid accent band with the page's icon, title, what it is
        // for, and what the page puts on it (a strip of sections); the page's parts overlap its rounded bottom edge
        <header className={styles.band}>
          <div className={styles.bandRow}>
            <span className={styles.pageIcon}><Icon icon={pageIcon} /></span>
            <div className={styles.pageHeading}>
              <p className={styles.pageSubtitle}>{subtitle}</p>
              <h1 className={styles.pageTitle}>{title}</h1>
            </div>
            {headerActions}
          </div>
          {band}
        </header>
      )}
      <div className={styles.content}>{children}</div>
    </m.div>
  );

  if (layout === "phone") {
    // the first four pages in the tab bar, under the thumb; the rest, the appearance and Log out behind More
    const tabs = nav.slice(0, 4);
    return (
      <div className={`${styles.shell} ${styles.phone} ${styles.fit}`}>
        <header className={`${styles.band} ${styles.phoneBand}`}>
          <div className={styles.bandRow}>
            <MonogramBadge name={businessName} />
            <div className={styles.pageHeading}>
              <p className={styles.pageSubtitle}>{subtitle}</p>
              <h1 className={styles.pageTitle}>{title}</h1>
            </div>
            {headerActions}
          </div>
          {band}
        </header>
        <main className={styles.phoneMain}>{page}</main>
        {phoneActions && <div className={styles.actionBar}>{phoneActions}</div>}
        <nav className={styles.tabBar} aria-label={businessName}>
          {tabs.map((n) => (
            <Link key={`${n.href}|${n.label}`} href={n.href} className={[styles.tab, n.active && styles.tabActive].filter(Boolean).join(" ")}
              aria-current={n.active ? "page" : undefined} onClick={(e) => go(e, n.href)}>
              <Icon icon={n.icon} /><span>{n.label}</span>
            </Link>
          ))}
          <button type="button" className={styles.tab} aria-expanded={menuOpen} onClick={() => setMenuOpen(true)}>
            <Icon icon={MoreHorizontal} /><span>{t("more")}</span>
          </button>
        </nav>
        {menu}
      </div>
    );
  }

  // a tablet held upright always shows the icons only; elsewhere the user chooses
  const forced = layout === "tablet" && portrait;
  const rail = forced || sidebar === "closed";
  const Toggle = rail ? (rtl ? PanelRightOpen : PanelLeftOpen) : (rtl ? PanelRightClose : PanelLeftClose);
  const move = { duration: duration.base / 1000, ease: easing.inOut };
  return (
    <div className={`${styles.shell} ${styles.fit}`}>
      <m.aside layout transition={move} className={[styles.sidebar, rail && styles.rail].filter(Boolean).join(" ")}>
        <m.div layout="position" transition={move} className={styles.sideInner}>
          <div className={styles.brand}>
            <MonogramBadge name={businessName} />{!rail && <span className={styles.brandName}>{businessName}</span>}
            {!forced && (
              <button type="button" className={styles.iconButton} data-help={sidebarHelp.id} aria-expanded={!rail}
                aria-label={t(rail ? "expand_sidebar" : "collapse_sidebar")} title={t(rail ? "expand_sidebar" : "collapse_sidebar")}
                onClick={() => storeSidebar(rail ? "open" : "closed")}><Icon icon={Toggle} /></button>
            )}
          </div>
          {links(rail)}
          <div className={styles.bottom}>
            {rail
              ? <button type="button" className={styles.iconButton} aria-label={t("menu")} onClick={() => setMenuOpen(true)}><Icon icon={Menu} /></button>
              : <AppearanceCard t={t} />}
            {account && accountRow(rail)}
          </div>
        </m.div>
      </m.aside>
      <main className={[styles.main, layout === "tablet" && styles.tabletMain].filter(Boolean).join(" ")}>{page}</main>
      {rail && menu}
    </div>
  );
}
