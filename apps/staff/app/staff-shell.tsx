"use client";
// apps/staff/app/staff-shell.tsx — the shell of every signed-in staff page: the shared AppShell with the signed-in
// business's name and, at the bottom of the menu, who is signed in and Log out (from the session, session.tsx). Pages
// use it instead of AppShell, so no page forgets Log out.
import { AppShell, type AppShellProps } from "@fasolya/ui/components/AppShell";
import { useSession } from "./session.tsx";

export function StaffShell(props: Omit<AppShellProps, "businessName" | "account">) {
  const { session, signOut } = useSession();
  return (
    <AppShell {...props} businessName={session?.business.name ?? ""}
      account={session ? { label: props.t(session.isOwner ? "account.owner" : "account.staff"), onSignOut: () => void signOut(),
        signOutLabel: props.t("sign_out") } : undefined} />
  );
}
