// apps/staff/services.container.ts — the one place the staff app picks its service implementations (CLAUDE.md
// section 5). Switching a service = changing this file; no page changes.
import type { Services } from "@fasolya/services/services";
import { mockOnlineOrders } from "@fasolya/services/mock/online-orders";
import { mockAuth } from "@fasolya/services/mock/auth";
import { mockMenu } from "@fasolya/services/mock/menu";
import { mockBills } from "@fasolya/services/mock/bills";
import { mockCustomers } from "@fasolya/services/mock/customers";
import { mockSuppliers } from "@fasolya/services/mock/suppliers";
import { mockInventory } from "@fasolya/services/mock/inventory";
import { mockExpenses } from "@fasolya/services/mock/expenses";
import { mockStaff } from "@fasolya/services/mock/staff";
import { mockSettings } from "@fasolya/services/mock/settings";
import { mockReports } from "@fasolya/services/mock/reports";
import { mockLogs } from "@fasolya/services/mock/logs";
import { supabaseServices } from "@fasolya/services/supabase/services";

// The Supabase project comes from the environment, set when the files are built (CLAUDE.md section 2, Keys per
// environment): development and preview builds get the development project only (DEVELOPMENT DATABASE RULE).
// With no project set, the app runs on pretend data.
// shortcut: always the cloud (SupabaseAdapter); the local server's address (<slug>.local.fasolya.com → LocalServerAdapter)
// is added with the local server (Build order, step 5)
export function createServices(): Services {
  const url = process.env.NEXT_PUBLIC_SUPABASE_URL;
  const key = process.env.NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY;
  if (url && key) return supabaseServices(url, key);
  return { auth: mockAuth(), db: { onlineOrders: mockOnlineOrders(), menu: mockMenu(), bills: mockBills(), customers: mockCustomers(),
    suppliers: mockSuppliers(), inventory: mockInventory(), expenses: mockExpenses(),
    staff: mockStaff(), settings: mockSettings(), reports: mockReports(), logs: mockLogs() } };
}
