"use client";
// shared/ui/components/AppShell.tsx — the MacBook shell around every signed-in page (ui-instructions.txt section 2).
// Desktop: the 288px sidebar (monogram, navigation, Appearance card) and the main canvas. Tablet: the same; in
// portrait the sidebar narrows to icons and the menu opens as a sheet. Phone: a top bar with the monogram, the page
// title and a menu button; the page's main actions sit in a bar at the bottom, within thumb reach.
import { useState, useSyncExternalStore, type ReactNode } from "react";
import Link from "next/link";
import { Menu, type LucideIcon } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { Modal } from "./Modal.tsx";
import { MonogramBadge } from "./MonogramBadge.tsx";
import { AppearanceCard } from "./AppearanceCard.tsx";
import { useLayoutClass } from "../useLayoutClass.ts";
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

const portraitStore = {
  subscribe: (cb: () => void) => { window.addEventListener("resize", cb); return () => window.removeEventListener("resize", cb); },
  get: () => window.innerHeight > window.innerWidth,
};

export function AppShell({ businessName, nav, title, t, headerActions, phoneActions, width = "full", children }: Props) {
  const layout = useLayoutClass();
  const portrait = useSyncExternalStore(portraitStore.subscribe, portraitStore.get, () => false);
  const [menuOpen, setMenuOpen] = useState(false);
  const links = (compact: boolean) => (
    <nav className={styles.nav} aria-label={businessName}>
      {nav.map((n) => (
        <Link key={`${n.href}|${n.label}`} href={n.href} className={[styles.link, n.active && styles.active].filter(Boolean).join(" ")}
          aria-current={n.active ? "page" : undefined} title={compact ? n.label : undefined} onClick={() => setMenuOpen(false)}>
          <Icon icon={n.icon} label={compact ? n.label : undefined} />{!compact && n.label}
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
    <div className={width === "reading" ? styles.reading : undefined}>
      {layout !== "phone" && (
        <div className={styles.pageHeader}><h1 className={styles.pageTitle}>{title}</h1>{headerActions}</div>
      )}
      {children}
    </div>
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

  const rail = layout === "tablet" && portrait;
  return (
    <div className={styles.shell}>
      <aside className={[styles.sidebar, rail && styles.rail].filter(Boolean).join(" ")}>
        <div className={styles.brand}><MonogramBadge name={businessName} />{!rail && businessName}</div>
        {links(rail)}
        <div className={styles.bottom}>
          {rail
            ? <button type="button" className={styles.iconButton} aria-label={t("menu")} onClick={() => setMenuOpen(true)}><Icon icon={Menu} /></button>
            : <AppearanceCard t={t} />}
        </div>
      </aside>
      <main className={[styles.main, layout === "tablet" && styles.tabletMain].filter(Boolean).join(" ")}>{page}</main>
      {rail && menu}
    </div>
  );
}
