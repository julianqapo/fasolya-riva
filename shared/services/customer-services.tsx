"use client";
// shared/services/customer-services.tsx — how the customer app's logic hooks get their services (CLAUDE.md section 5):
// apps/customer/services.container.ts builds them once and puts them in <CustomerServicesProvider>; a logic hook calls
// useCustomerServices(). Views never touch services. Its own provider, apart from the staff app's (services.tsx),
// because a customer login has none of the staff services and the staff app none of these.
import { createContext, useContext, type ReactNode } from "react";
import type { CustomerServices } from "./customer.ts";
export type { CustomerServices };

const Ctx = createContext<CustomerServices | null>(null);

export function CustomerServicesProvider({ services, children }: { services: CustomerServices; children: ReactNode }) {
  return <Ctx.Provider value={services}>{children}</Ctx.Provider>;
}

export function useCustomerServices(): CustomerServices {
  const s = useContext(Ctx);
  if (!s) throw new Error("useCustomerServices needs <CustomerServicesProvider> around the app (apps/customer/services.container.ts)");
  return s;
}
