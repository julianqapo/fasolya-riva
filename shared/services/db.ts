// shared/services/db.ts — the database, as the apps see it: one interface per area, filled by an adapter (Supabase, the
// local server, or the pretend one for building and tests). CLAUDE.md section 5. A new area adds one line here.
import type { OnlineOrdersDb } from "./online-orders.ts";

export type Db = {
  onlineOrders: OnlineOrdersDb;
};
