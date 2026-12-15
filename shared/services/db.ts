// shared/services/db.ts — the database, as the apps see it: one interface per area, filled by an adapter (Supabase, the
// local server, or the pretend one for building and tests). CLAUDE.md section 5. A new area adds one line here.
import type { OnlineOrdersDb } from "./online-orders.ts";
import type { PushService } from "./push.ts";
import type { MenuDb } from "./menu.ts";
import type { BillsDb } from "./bills.ts";
import type { CustomersDb } from "./customers.ts";
import type { SuppliersDb } from "./suppliers.ts";
import type { InventoryDb } from "./inventory.ts";
import type { ExpensesDb } from "./expenses.ts";
import type { StaffDb } from "./staff.ts";
import type { SettingsDb } from "./settings.ts";
import type { ReportsDb } from "./reports.ts";
import type { InsightsDb } from "./insights.ts";
import type { LogsDb } from "./logs.ts";
import type { PrintersDb } from "./printers.ts";
import type { BookingsDb } from "./bookings.ts";
import type { CorrectionsDb } from "./corrections.ts";
import type { HistoryDb } from "./history.ts";
import type { ShopPcDb } from "./shop-pc.ts";
import type { AuthService } from "./auth.ts";

export type Db = {
  onlineOrders: OnlineOrdersDb;
  menu: MenuDb;
  bills: BillsDb;
  customers: CustomersDb;
  suppliers: SuppliersDb;
  inventory: InventoryDb;
  expenses: ExpensesDb;
  staff: StaffDb;
  settings: SettingsDb;
  reports: ReportsDb;
  insights: InsightsDb;
  logs: LogsDb;
  printers: PrintersDb;
  bookings: BookingsDb;
  corrections: CorrectionsDb;
  history: HistoryDb;
  shopPc: ShopPcDb;
};

/** Everything an app's logic hooks may use (useServices): the database, the login, and push on this device. */
export type Services = { db: Db; auth: AuthService; push: PushService };
