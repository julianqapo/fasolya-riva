// apps/staff/services.container.ts — the one place the staff app picks its service implementations (CLAUDE.md
// section 5). Switching a service = changing this file; no page changes.
import type { Services } from "@fasolya/services/services";
import { mockOnlineOrders } from "@fasolya/services/mock/online-orders";

// shortcut: pretend data until login and the Supabase adapter are built (CLAUDE.md Build order, step 3); then this picks
// SupabaseAdapter or LocalServerAdapter from the address the page was opened on, with keys from the environment
// (DEVELOPMENT DATABASE RULE)
export function createServices(): Services {
  return { db: { onlineOrders: mockOnlineOrders() } };
}
