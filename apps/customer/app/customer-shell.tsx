"use client";
// apps/customer/app/customer-shell.tsx — the frame of every customer page, exactly as designed in
// parked/apple-design/customer.html ("Fresh", owner 2026-11-27): never the staff side menu (CLAUDE.md section 0, parked/).
//   Phone: a row with Back (when opened from another page) and the page's buttons (scan, the bell, the "?" last), the
//   large title with one line under it, the page's own tools, the page scrolling inside itself, the page's floating bar,
//   and a floating tab bar with the four tabs (Places, Orders, History, Account; Account shows the customer's photo).
//   A detail (your order, a chat, a visit) opens over the page on the phone, with Back to the page.
//   Tablet and desktop: a top bar like a shop's website (Fasolya, the four tabs in a pill, the page's tools, scan, the
//   bell, the customer's picture, the "?" last), the page below it across the whole width, and the detail as a
//   floating card beside it.
// The page never scrolls; only its lists and the detail's lines scroll inside themselves (FITS THE SCREEN). Changing page slides the
// new one in (NOTHING POPS IN). Pages give their words, help and parts; this file decides where they sit.
import { createContext, type ReactNode } from "react";
import Link from "next/link";
import { usePathname } from "next/navigation";
import { m } from "motion/react";
import { ChevronLeft, ChevronRight, Clock, House, ShoppingBag, UserRound, type LucideIcon } from "lucide-react";
import { AppLogo } from "@fasolya/ui/components/AppLogo";
import { Icon } from "@fasolya/ui/components/Icon";
import { HelpButton } from "@fasolya/ui/components/HelpButton";
import type { PageHelp } from "@fasolya/ui/help";
import type { LayoutClass } from "@fasolya/ui/layout-class";
import { duration, easing } from "@fasolya/ui/motion";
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
  /** Opened from another page: Back above the title (phone) or before it (large screens). */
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
  /** The scan and bell buttons (frame.tsx), before the "?". */
  buttons?: ReactNode;
  /** The page's own key for the slide-in when its content changes (a tab of the table page). */
  contentKey?: string;
  children: ReactNode;
};

/** The open page's title, for the windows the frame opens (Scan): their header line says where you are (CLEAR HEADERS),
 *  as designed ("Places", "Riva", "Table 5"). */
export const PageTitle = createContext("");

export function CustomerShell(p: ShellProps) {
  return <PageTitle.Provider value={p.title}><Shell {...p} /></PageTitle.Provider>;
}

function Shell(p: ShellProps) {
  const path = usePathname();
  const on = tabOf(path);
  const { session, photoUrl } = useSession();
  const enter = { initial: { opacity: 0, y: 8 }, animate: { opacity: 1, y: 0 }, transition: { duration: duration.base / 1000, ease: easing.out } };
  const key = `${path}|${p.contentKey ?? ""}|${p.phoneDetail ? "detail" : ""}`;
  const help = <HelpButton help={p.help} t={p.t} rtl={p.rtl} className={frame.help} />;   // the "?" as designed: orange, like scan and the bell

  if (p.layout === "phone") {
    const det = p.phoneDetail && p.detail;
    const BackIcon = p.rtl ? ChevronRight : ChevronLeft;
    const back = det ? { label: p.title, onBack: p.phoneDetail!.onBack } : p.back;
    return (
      <div className={styles.pshell} data-layout="phone">
        <header className={styles.ptop}>
          <div className={styles.nb}>
            {back ? <button type="button" className={styles.bk} onClick={back.onBack} data-help="back"><Icon icon={BackIcon} size={22} />{back.label}</button> : <span />}
            <span className={styles.nbt}>{p.buttons}{help}</span>
          </div>
          <h1 className={styles.lt}>{det ? p.phoneDetail!.title : p.title}{!det && p.titleAfter}</h1>
          {!det && <p className={styles.psub}>{p.subtitle}</p>}
          {!det && p.phoneTools && <div className={styles.ptools}>{p.phoneTools}</div>}
        </header>
        <m.main key={key} className={`${styles.body} ${det ? styles.detailIn : ""}`} {...enter}>{det ? p.detail : p.children}</m.main>
        {!det && p.phoneBar}
        <nav className={styles.tabs} aria-label={p.t("tabs")}>
          {TABS.map((tb) => (
            <Link key={tb.href} href={tb.href} className={`${styles.tab} ${on === tb.href ? styles.on : ""}`} data-help="tabs"
              aria-current={on === tb.href ? "page" : undefined}>
              {tb.href === "/account" && session?.profile && session.profile.photoChoice !== "none" ? <Avatar profile={session.profile} url={photoUrl} size="tab" /> : <Icon icon={tb.icon} size={25} />}
              {p.t(tb.key)}
            </Link>
          ))}
        </nav>
      </div>
    );
  }

  const BackIcon = p.rtl ? ChevronRight : ChevronLeft;
  return (
    <div className={styles.cshell} data-layout={p.layout}>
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
          {session?.profile && <Link href="/account" className={styles.avMe} data-help="tabs" aria-label={p.t("tab.account")}><Avatar profile={session.profile} url={photoUrl} /></Link>}
          {help}
        </div>
      </header>
      <div className={styles.cmain}>
        <section className={styles.cpage}>
          <div className={`${styles.chead} ${p.noHeading ? styles.chNo : ""}`}>
            {p.back && <button type="button" className={styles.cback} onClick={p.back.onBack} data-help="back"><Icon icon={BackIcon} size={16} />{p.back.label}</button>}
            {!p.noHeading && <><h1>{p.title}{p.titleAfter}</h1><p>{p.subtitle}</p></>}
          </div>
          {p.top}
          <m.main key={key} className={styles.body} {...enter}>{p.children}</m.main>
        </section>
        {p.detail && <m.aside key={`${key}|d`} className={styles.cdetail} {...enter}>{p.detail}</m.aside>}
      </div>
    </div>
  );
}
