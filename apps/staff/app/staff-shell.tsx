"use client";
// apps/staff/app/staff-shell.tsx — the shell of every signed-in staff page: the shared AppShell with the signed-in
// business's name, the counts beside Kitchen and Online orders (nav-counts.logic.ts), and the user card at the bottom of
// the menu: who is signed in (their username, or "Owner"), their role and the business, opening the look, the language
// and Log out (from the session, session.tsx), as designed in parked/apple-design/. Pages use it instead of AppShell, so
// no page forgets Log out.
import { AppShell, type AppShellProps } from "@fasolya/ui/components/AppShell";
import { useSession } from "./session.tsx";
import { useNavCounts } from "./nav-counts.logic.ts";

export function StaffShell(props: Omit<AppShellProps, "businessName" | "account">) {
  const { session, signOut } = useSession();
  const counts = useNavCounts();
  const nav = props.nav.map((n) => ({ ...n, count: counts[n.href] || undefined }));
  const role = props.t(session?.isOwner ? "role.owner" : "role.staff");
  return (
    <AppShell {...props} nav={nav} businessName={session?.business.name ?? ""}
      businessDetail={session ? props.t(`type.${session.business.type}`) : undefined}
      account={session ? { label: session.username ?? role,
        detail: session.username ? `${role} · ${session.business.name}` : session.business.name,
        onSignOut: () => void signOut(), signOutLabel: props.t("sign_out") } : undefined} />
  );
}
