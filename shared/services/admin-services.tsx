"use client";
// shared/services/admin-services.tsx — how the admin app's logic hooks get their services (CLAUDE.md section 5):
// apps/admin/services.container.ts builds them once and puts them in <AdminServicesProvider>; a logic hook calls
// useAdminServices(). Views never touch services. Its own provider, apart from the staff and customer apps', because an
// admin's login has none of their services and they none of these.
import { createContext, useContext, type ReactNode } from "react";
import type { AdminServices } from "./admin.ts";
export type { AdminServices };

const Ctx = createContext<AdminServices | null>(null);

export function AdminServicesProvider({ services, children }: { services: AdminServices; children: ReactNode }) {
  return <Ctx.Provider value={services}>{children}</Ctx.Provider>;
}

export function useAdminServices(): AdminServices {
  const s = useContext(Ctx);
  if (!s) throw new Error("useAdminServices needs <AdminServicesProvider> around the app (apps/admin/services.container.ts)");
  return s;
}
