"use client";
// apps/staff/app/staff-install.tsx — the staff app's install state (shared/ui/install-state.tsx) with this app's name and,
// for a hybrid business on its cloud address, the line that says where to install it to take orders (CLAUDE.md section 6,
// Install guide: an app installed from the cloud address can only view).
import type { ReactNode } from "react";
import { InstallProvider } from "@fasolya/ui/install-state";
import { useT } from "@fasolya/ui/language";
import { restaurant } from "../business-types/restaurant.ts";
import { useSession } from "./session.tsx";

export function StaffInstall({ children }: { children: ReactNode }) {
  const { session } = useSession();
  const t = useT();
  const note = session?.business.syncType === "hybrid"
    ? t("install.local").replace("{address}", `${session.business.slug}.local.fasolya.com`) : undefined;
  return <InstallProvider appName={restaurant.appName} note={note}>{children}</InstallProvider>;
}
