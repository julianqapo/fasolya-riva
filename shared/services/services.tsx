"use client";
// shared/services/services.tsx — how logic hooks get their services (CLAUDE.md section 5): each app's
// services.container.ts builds them once and puts them in <ServicesProvider>; a logic hook calls useServices(). Views
// never touch services.
import { createContext, useContext, type ReactNode } from "react";
import type { Db } from "./db.ts";

export type Services = { db: Db };

const ServicesContext = createContext<Services | null>(null);

export function ServicesProvider({ services, children }: { services: Services; children: ReactNode }) {
  return <ServicesContext.Provider value={services}>{children}</ServicesContext.Provider>;
}

export function useServices(): Services {
  const s = useContext(ServicesContext);
  if (!s) throw new Error("useServices needs <ServicesProvider> around the app (services.container.ts)");
  return s;
}
