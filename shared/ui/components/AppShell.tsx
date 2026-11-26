"use client";
// shared/ui/components/AppShell.tsx — the MacBook shell around every signed-in page (ui-instructions.txt section 2).
// Desktop: the 288px sidebar (monogram, navigation, Appearance card) and the main canvas. Tablet: the same; in
// portrait the sidebar narrows to icons and the menu opens as a sheet. Phone: a top bar with the monogram, the page
// title and a menu button; the page's main actions sit in a bar at the bottom, within thumb reach.
// Moving between pages (section 6, Page changes): the active item's highlight slides to the new item, the old page
// fades and moves 12px away, and the new one comes in from 12px, overlapping by 50ms; mirrored in right-to-left.
// On tablet and desktop the shell is exactly the screen's height: the page never scrolls, its parts (Panel) and the
// sidebar scroll inside themselves, and the sidebar collapses to its icons to give the page more space, remembered on
// the device (CLAUDE.md section 6, FITS THE SCREEN, SCROLLS INSIDE, COLLAPSES TO FOCUS). The phone scrolls as a whole.
import { useEffect, useRef, useState, useSyncExternalStore, type MouseEvent, type ReactNode } from "react";
import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { m } from "motion/react";
import { Menu, PanelLeftClose, PanelLeftOpen, PanelRightClose, PanelRightOpen, type LucideIcon } from "lucide-react";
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
import type { HelpEntry } from "../help.ts";
import styles from "./AppShell.module.css";

export type NavItem = { href: string; label: string; icon: LucideIcon; active?: boolean };

type Props = {
  businessName: string;
  nav: NavItem[];
  title: string;              // the page's title (phone top bar, page header)
  t: (key: string) => string;
  headerActions?: ReactNode;  // e.g. the HelpButton: same place on every page
  phoneActions?: ReactNode;   // the page's main actions, at the bottom on phones
  width?: "reading" | "full"; // reading pages center at 896px; working pages use the full width
  children: ReactNode;
};

/** The help of the sidebar's collapse button; each page lists it with its own buttons (words in shared/ui/i18n). */
export const sidebarHelp: HelpEntry = { id: "sidebar-toggle", title: "help.sidebar.title", summary: "help.sidebar.summary",
  steps: ["help.sidebar.step.1"] };

const portraitStore = {
  subscribe: (cb: () => void) => { window.addEventListener("resize", cb); return () => window.removeEventListener("resize", cb); },
  get: () => window.innerHeight > window.innerWidth,
};

export function AppShell({ businessName, nav, title, t, headerActions, phoneActions, width = "full", children }: Props) {
  const layout = useLayoutClass();
  const portrait = useSyncExternalStore(portraitStore.subscribe, portraitStore.get, () => false);
  const [menuOpen, setMenuOpen] = useState(false);
  const rtl = LANGUAGES[useLanguage().language].dir === "rtl";
  const away = rtl ? 12 : -12;   // "back" in the reading direction
  // a tablet starts with the sidebar as icons (its screen is narrow), a computer with it open; the user's choice wins
  const [sidebar, storeSidebar] = useStored("fasolya:sidebar", layout === "tablet" ? "closed" : "open");
  const router = useRouter();
  const pathname = usePathname();
  const [leaving, setLeaving] = useState(false);
  const safety = useRef<ReturnType<typeof setTimeout>>(undefined);
  useEffect(() => () => clearTimeout(safety.current), []);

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
    <nav className={styles.nav} aria-label={businessName}>
      {nav.map((n) => (
        <Link key={`${n.href}|${n.label}`} href={n.href} className={[styles.link, n.active && styles.active].filter(Boolean).join(" ")}
          aria-current={n.active ? "page" : undefined} title={compact ? n.label : undefined} onClick={(e) => go(e, n.href)}>
          {n.active && <m.span layoutId={`nav-active-${compact ? "rail" : "list"}`} className={styles.indicator}
            transition={{ duration: duration.base / 1000, ease: easing.inOut }} aria-hidden />}
          <span className={styles.linkInside}><Icon icon={n.icon} label={compact ? n.label : undefined} />{!compact && n.label}</span>
        </Link>
      ))}
    </nav>
  );
  const menu = (
    <Modal open={menuOpen} onClose={() => setMenuOpen(false)} title={businessName} closeLabel={t("close")}>
      {links(false)}
      <div className={styles.bottom}><AppearanceCard t={t} /></div>
    </Modal>
  );
  const page = (
    <m.div className={[styles.page, width === "reading" && styles.reading].filter(Boolean).join(" ")}
      initial={{ opacity: 0, x: -away }}
      animate={leaving ? { opacity: 0, x: away, transition: { duration: duration.fast / 1000, ease: easing.in } }
        : { opacity: 1, x: 0, transition: { duration: duration.base / 1000, ease: easing.out } }}>
      {layout !== "phone" && (
        <div className={styles.pageHeader}><h1 className={styles.pageTitle}>{title}</h1>{headerActions}</div>
      )}
      <div className={styles.content}>{children}</div>
    </m.div>
  );

  if (layout === "phone") {
    return (
      <div className={`${styles.shell} ${styles.phone}`}>
        <header className={styles.topbar}>
          <MonogramBadge name={businessName} />
          <h1 className={styles.topbarTitle}>{title}</h1>
          {headerActions}
          <button type="button" className={styles.iconButton} aria-label={t("menu")} aria-expanded={menuOpen}
            onClick={() => setMenuOpen(true)}><Icon icon={Menu} /></button>
        </header>
        <main className={styles.phoneMain}>{page}</main>
        {phoneActions && <div className={styles.actionBar}>{phoneActions}</div>}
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
          </div>
        </m.div>
      </m.aside>
      <main className={[styles.main, layout === "tablet" && styles.tabletMain].filter(Boolean).join(" ")}>{page}</main>
      {rail && menu}
    </div>
  );
}
