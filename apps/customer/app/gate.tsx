"use client";
// apps/customer/app/gate.tsx — pages that need an account (Places, Orders, History, Account) wrap their content in
// <SignedIn>: a device that is not signed in, or signed in without the name step done, goes to the login page, which
// sends it back here after (?next=). A place's own page (go.fasolya.com/<slug>) never needs it: anyone may look at a
// business; an account is needed only to order (CLAUDE.md section 1, Web addresses).
import { useEffect, type ReactNode } from "react";
import { usePathname, useRouter } from "next/navigation";
import { useSession } from "./session.tsx";

export function SignedIn({ children }: { children: ReactNode }) {
  const { session, ready } = useSession();
  const router = useRouter();
  const path = usePathname();
  const ok = !!session?.profile;
  useEffect(() => { if (ready && !ok) router.replace(`/login?next=${encodeURIComponent(path)}`); }, [ready, ok, router, path]);
  return ok ? <>{children}</> : null;   // nothing flashes before the login page opens
}
