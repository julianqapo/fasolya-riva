"use client";
// apps/admin/app/admin-shell.tsx — the shell of every signed-in admin page: the shared AppShell (the look "Apple-like + Blanc
// menu", CLAUDE.md section 6) with Fasolya's own mark where the staff app shows the business's initials (the admin app serves
// no one business), the menu (Overview, Businesses, Shop PCs, Errors, Alerts with its unseen count, Settings), and the user
// card: the admin's email, this device's notifications and Log out. Pages use it instead of AppShell, so no page forgets Log out.
import { useEffect, useSyncExternalStore } from "react";
import { Bell, Bug, LayoutDashboard, MonitorCog, Settings, Store } from "lucide-react";
import { AppShell, type AppShellProps, type NavItem } from "@fasolya/ui/components/AppShell";
import { AppLogo } from "@fasolya/ui/components/AppLogo";
import { useAdminServices } from "@fasolya/services/admin-services";
import { useSession } from "./session.tsx";
import { useAdminPush } from "./admin-push.ts";
import { useOnReturn } from "./on-return.ts";
import styles from "./admin-shell.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** The menu, in order; `active` is the page's own address. */
export function adminNav(t: T, active: string, unseen = 0): NavItem[] {
  const watch = t("nav.group.watch"), team = t("nav.group.team");
  return [
    { href: "/overview/", label: t("nav.overview"), icon: LayoutDashboard, group: watch },
    { href: "/businesses/", label: t("nav.businesses"), icon: Store, group: watch },
    { href: "/shop-pcs/", label: t("nav.shop_pcs"), icon: MonitorCog, group: watch },
    { href: "/errors/", label: t("nav.errors"), icon: Bug, group: watch },
    { href: "/alerts/", label: t("nav.alerts"), icon: Bell, group: watch, count: unseen || undefined },
    { href: "/settings/", label: t("nav.settings"), icon: Settings, group: team },
  ].map((n) => ({ ...n, active: n.href === active }));
}

// the unseen alerts count, shared by every page's menu and the Alerts page, read again every minute, on return, and whenever
// Alerts marks some seen; an ask while one is already in flight queues one follow-up read so post-markSeen refreshes never drop
let unseen: number | null = null;
const listeners = new Set<() => void>();
let asking = false;
let queued = false;
let seq = 0;
let read: (() => Promise<number>) | null = null;
const notify = () => listeners.forEach((l) => l());
/** Reads the count again now (the Alerts page, after marking alerts seen). */
export function refreshUnseen(): void {
  if (!read) return;
  if (asking) { queued = true; return; }
  asking = true;
  queued = false;
  const mine = ++seq;
  read().then((n) => { if (mine === seq) { unseen = n; notify(); } }, () => undefined).finally(() => {
    asking = false;
    if (queued && read) refreshUnseen();
  });
}
export function resetUnseen(): void {
  seq++;
  queued = false;
  if (unseen !== null) { unseen = null; notify(); }
}
const subscribe = (l: () => void) => { listeners.add(l); return () => { listeners.delete(l); }; };
/** The live unseen alerts count, shared with the Alerts page's filter badge. */
export function useUnseen(): number | null {
  return useSyncExternalStore(subscribe, () => unseen, () => null);
}

export function AdminShell({ active, ...props }: Omit<AppShellProps, "businessName" | "account" | "nav" | "badge" | "notifications"> & { active: string }) {
  const { session, signOut } = useSession();
  const { db } = useAdminServices();
  const notifications = useAdminPush();
  useEffect(() => {
    if (!session) { resetUnseen(); return; }
    const reader = () => db.alerts({ show: "unseen", offset: 0 }).then((p) => p.unseen);
    read = reader;
    refreshUnseen();
    const h = setInterval(refreshUnseen, 60_000);
    return () => { clearInterval(h); if (read === reader) read = null; };
  }, [db, session]);
  useOnReturn(() => { if (session) refreshUnseen(); });
  const count = useUnseen() ?? 0;
  const t = props.t;
  return (
    <AppShell {...props} nav={adminNav(t, active, count)} businessName={t("app.name")} businessDetail={t("app.detail")}
      badge={<span className={styles.badge}><AppLogo /></span>} notifications={session ? notifications : undefined}
      account={session ? { label: session.email, detail: t("role.admin"), onSignOut: () => void signOut(), signOutLabel: t("sign_out") } : undefined} />
  );
}
