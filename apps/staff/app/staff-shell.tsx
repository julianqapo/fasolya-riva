"use client";
// apps/staff/app/staff-shell.tsx — the shell of every signed-in staff page: the shared AppShell with the signed-in
// business's name (the app's name while it is not known who is signed in), the counts beside Kitchen and Online orders (nav-counts.logic.ts), and the user card at the bottom of
// the menu: who is signed in (their username, or "Owner"), their role and the business, opening the look, the language
// and Log out (from the session, session.tsx), as designed in parked/apple-design/. Pages use it instead of AppShell, so
// no page forgets Log out. A hybrid business on its cloud address is view only (CLAUDE.md section 2): every shared button
// and switch is disabled (shared/ui/view-only.ts) and a line under the top bar says where changes are made. On a shop PC
// moving back to the cloud, a line under the top bar shows how far the move is (shop-pc-move.tsx); a ticket a printer
// never took shows "Printer problem" there too (print-problem.tsx). Buttons this login may not press are faded, and a line
// says what it lacks (allowed.tsx).
import { Eye } from "lucide-react";
import { AppShell, type AppShellProps } from "@fasolya/ui/components/AppShell";
import { Icon } from "@fasolya/ui/components/Icon";
import { isolate } from "@fasolya/ui/i18n";
import { ViewOnlyProvider } from "@fasolya/ui/view-only";
import { TYPE } from "../business-types/current.ts";
import { useSession } from "./session.tsx";
import { useNavCounts } from "./nav-counts.logic.ts";
import { useStaffPush } from "./staff-push.ts";
import { onShopPc } from "./local-address.ts";
import { MoveNotice } from "./shop-pc-move.tsx";
import { ClockProblem } from "./clock-problem.tsx";
import { UpdateNotice } from "./update-notice.tsx";
import { PrintProblem } from "./print-problem.tsx";
import { EmergencyNotice } from "./shop-pc-emergency.tsx";
import { NotAllowed, NotAllowedLine } from "./allowed.tsx";
import styles from "./staff-shell.module.css";

export function StaffShell(props: Omit<AppShellProps, "businessName" | "account">) {
  const { session, signOut } = useSession();
  const counts = useNavCounts();
  const notifications = useStaffPush();
  const nav = props.nav.map((n) => ({ ...n, count: counts[n.href] || undefined }));
  const role = props.t(session?.isOwner ? "role.owner" : "role.staff");
  // a hybrid business changes data only on its shop PC; on the shop PC's own address it is not view only
  const viewOnly = session?.business.syncType === "hybrid" && !onShopPc();
  return (
    <ViewOnlyProvider value={viewOnly}>
      {/* what this login may not do here: its buttons faded on the whole page, and one line naming them (allowed.tsx) */}
      <NotAllowed>
      <AppShell {...props} nav={nav} businessName={session?.business.name ?? TYPE.appName} notifications={session ? notifications : undefined}
        businessDetail={session ? props.t(`type.${session.business.type}`) : undefined}
        account={session ? { label: session.username ?? role,
          // the business's name moves to the next line whole ("Owner ·" then "Riva Grill"), never split ("Owner · Riva" then
          // "Grill"; 2026-12-11)
          detail: session.username ? <>{role} · <span className={styles.keep}>{session.business.name}</span></> : session.business.name,
          onSignOut: () => void signOut().catch(() => undefined), signOutLabel: props.t("sign_out") } : undefined}>
        {viewOnly && session && (
          <p className={styles.viewOnly} role="note"><Icon icon={Eye} size={15} />
            {props.t("view_only").replace("{address}", isolate(`${session.business.slug}.local.fasolya.com`))}</p>
        )}
        {/* the lines under the top bar, in one box that never shrinks: inside the page's column a short phone squeezed
            each sliding line, down to nothing (STRICT SCREEN RULES 22; 2026-12-11) */}
        <div className={styles.lines}>
        {/* on a shop PC moving back to the cloud: how far, and the time left (shop-pc-move.tsx) */}
        {/* the shop PC's emergency page (plain http during an outage): whose PC, and when to go back (shop-pc-emergency.tsx) */}
        <EmergencyNotice business={session?.business.name ?? ""} />
        <MoveNotice />
        <ClockProblem show={!!session?.isOwner} />
        {/* a new version of the shop PC waits for the owner's Update now (update-notice.tsx) */}
        <UpdateNotice show={!!session?.isOwner} />
        {/* a ticket a printer never took (print-problem.tsx) */}
        <PrintProblem />
        <NotAllowedLine />
        </div>
        {props.children}
      </AppShell>
      </NotAllowed>
    </ViewOnlyProvider>
  );
}
