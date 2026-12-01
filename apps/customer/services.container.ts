// apps/customer/services.container.ts — the one place the customer app picks its service implementations (CLAUDE.md
// section 5). The customer app always uses the cloud (never a shop's local server): reads straight from Supabase, writes
// through the customer cloud API. The project comes from the environment: development and preview builds get the
// development project only (DEVELOPMENT DATABASE RULE).
import type { CustomerServices } from "@fasolya/services/customer";
import { supabaseCustomerServices } from "@fasolya/services/supabase/customer";

export function createServices(): CustomerServices {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  if (!url || !key) throw new Error("No database set: copy apps/customer/.env.example to apps/customer/.env.local and fill in the development project");
  return supabaseCustomerServices(url, key, process.env.NEXT_PUBLIC_VAPID_PUBLIC_KEY);   // the push key is public; none = no push
}
