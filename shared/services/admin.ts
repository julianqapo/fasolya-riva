// shared/services/admin.ts — what the admin app (apps/admin, admin.fasolya.com) asks of the cloud: the admin's own email login,
// and every admin function (sql/rpc/admin_*.sql; ADMIN LOGIN RULE, ADMIN TABLE RULE in sql/RULES.md). The pages know only this
// interface; the admin app's services.container.ts gives it the real one (supabase/admin.ts). Every read and change is one
// database function, which checks the admin itself (fn_admin_login): the app only helps the person.
import type { PushService } from "./push.ts";

/** The four app languages, the one a code email is written in. */
export type AdminLanguage = "en" | "ar" | "syr" | "ku";

/** Who is signed in on this device: an admin_user row, linked to this email login by admin_sign_in. */
export type AdminSession = { id: number; email: string };

export interface AdminAuth {
  /** The admin signed in on this device, or null. A login that is not an admin's is signed out here (NO_PERMISSION). */
  current(): Promise<AdminSession | null>;
  /** Hears signing in and out on this device; returns the way to stop. */
  onChange(listener: (s: AdminSession | null) => void): () => void;
  /** Sends the 6-digit code to the email (EMAIL CODE LOGIN RULE). Errors: CODE_TOO_SOON, EMAIL_LIMIT, SIGNUPS_CLOSED,
   *  INVALID_VALUE, TIMEOUT, OFFLINE. */
  sendCode(email: string, language: AdminLanguage): Promise<void>;
  /** Checks the code, then admin_sign_in links this login to its admin row the first time. Errors: WRONG_CODE,
   *  LOGIN_BLOCKED, NO_PERMISSION (not an admin: this device is signed out again), EMAIL_LOGIN_NEEDED. */
  verifyCode(email: string, code: string): Promise<AdminSession>;
  /** A new code for the admin already signed in, before a change (ADMIN_CODE_NEEDED: a change needs a code from the last
   *  10 minutes). The same login, renewed; the admin stays signed in if it is refused. */
  sendFreshCode(language: AdminLanguage): Promise<void>;
  verifyFreshCode(code: string): Promise<void>;
  signOut(): Promise<void>;
}

/** admin_business_counts: one block of numbers (all, or one business type). */
export type BusinessCounts = { total: number; paid: number; free: number; unpaid: number; closed: number; active: number;
  signed_up_7d: number; signed_up_30d: number };
export type Counts = { all: BusinessCounts; by_type: Record<string, BusinessCounts> };

export type BusinessStatus = "paid" | "free" | "unpaid" | "closed";
export type BusinessFilter = "all" | BusinessStatus | "active" | "inactive";
export type BusinessSort = "name" | "created_at" | "subscribed_until" | "last_activity_at";
/** admin_list_businesses: one row. Dates as the database gives them (ISO text). */
export type BusinessRow = { id: number; name: string; organization_slug: string; email: string | null; business_type: string;
  sync_type: "cloud" | "hybrid"; created_at: string; closed_at: string | null; subscribed_until: string | null; status: BusinessStatus;
  is_active: boolean; last_activity_at: string | null; server_version: string | null; server_version_at: string | null; last_synced_at: string | null };
export type Paged<R> = { rows: R[]; total: number };

/** admin_business_detail: one business, its months, the plans an admin may add, and what admins did to it. */
export type Month = { id: number; plan_name: string; price: number; currency: string; starts_at: string; expire_at: string;
  source: "free" | "online" | "admin"; reversed_at: string | null; can_reverse: boolean };
export type Plan = { id: number; name: string; price: number; currency: string };
export type AdminAction = { id: number; created_at: string; admin_email: string; action: string; reason: string;
  details: Record<string, unknown> | null; id_business?: number | null; business_name?: string | null };
export type BusinessDetail = { business: Omit<BusinessRow, "server_version" | "server_version_at" | "last_synced_at">;
  months: Month[]; plans: Plan[]; actions: AdminAction[] };

export type ShopPcShow = "all" | "problem" | "waiting";
export type ShopPcSort = "name" | "pc_seen_at" | "unsent" | "server_version" | "errors_24h";
export type ShopPcRow = { id: number; name: string; organization_slug: string; business_type: string; sync_type: "cloud" | "hybrid";
  switch_requested_to: string | null; has_server: boolean; approved_at: string | null; server_version: string | null;
  server_version_at: string | null; pc_seen_at: string | null; unsent: number | null; last_synced_at: string | null;
  sync_problem: "OUT_OF_TOUCH" | "STUCK" | "SWITCH_REFUSED" | null; waiting_since: string | null; errors_24h: number };
export type ShopPcPage = Paged<ShopPcRow> & { problems: number; waiting: number };

export type ErrorPeriod = "24h" | "7d" | "30d";
export type ErrorSeverity = "all" | "critical" | "warning";
export type ErrorSort = "last_at" | "times" | "error_code" | "business";
/** admin_list_errors: one error code at one business (or none), counted over the period. */
export type ErrorGroup = { error_code: string; id_business: number | null; business_name: string | null; organization_slug: string | null;
  severity: string; times: number; first_at: string; last_at: string; last_message: string | null };
export type ErrorPage = Paged<ErrorGroup> & { critical: number };
export type ErrorRow = { id: number; created_at: string; severity: string; origin: string; message: string | null;
  details: Record<string, unknown> | null; table_name: string | null; row_id: number | null };

export type AlertKind = "critical_error" | "shop_pc_silent" | "sync_stuck" | "nightly_job_missed" | "push_not_sent" | "backup_missing";
export type Alert = { id: number; kind: AlertKind; id_business: number | null; business_name: string | null; ref: string | null;
  times: number; first_at: string; last_at: string; email_sent_at: string | null; push_sent_at: string | null; seen_at: string | null };
export type AlertPage = Paged<Alert> & { unseen: number };

export type Backup = { id: number; name: string; file_name: string; size_bytes: number; finished_at: string };
export type Backups = { rows: Backup[]; latest_at: string | null; missing: boolean };

/** One admin on the Settings list (admin_list_admins; a deleted admin is not on it). kept: support@fasolya.com, never switched
 *  off or deleted (ADMIN_KEPT, 0391). */
export type Admin = { id: number; email: string; created_at: string; disabled_at: string | null; signed_in: boolean; me: boolean; kept: boolean };
export type AlertEmail = { id: number; email: string; added_at: string; added_by: string };

/** A change that answers "already": it was saved before (a "Try again" after a lost answer), so nothing new was saved. */
export type Done = { id: number; already?: boolean };

export interface AdminDb {
  counts(): Promise<Counts>;
  businesses(q: { type: string | null; status: BusinessFilter; search: string; sort: BusinessSort; descending: boolean; offset: number }): Promise<Paged<BusinessRow>>;
  business(idBusiness: number): Promise<BusinessDetail>;
  /** admin_add_month: the request key makes a "Try again" return the month the first try saved (REQUEST KEY RULE). */
  addMonth(requestKey: string, idBusiness: number, idPlan: number, reason: string): Promise<{ id: number; subscribed_until: string }>;
  reverseMonth(idMonth: number, reason: string): Promise<{ id: number; already?: boolean }>;
  shopPcs(q: { show: ShopPcShow; search: string; sort: ShopPcSort; descending: boolean; offset: number }): Promise<ShopPcPage>;
  errors(q: { period: ErrorPeriod; severity: ErrorSeverity; search: string; sort: ErrorSort; descending: boolean; offset: number }): Promise<ErrorPage>;
  errorRows(q: { code: string; idBusiness: number | null; period: ErrorPeriod }): Promise<ErrorRow[]>;
  alerts(q: { show: "all" | "unseen"; offset: number }): Promise<AlertPage>;
  markSeen(ids: number[]): Promise<void>;
  backups(): Promise<Backups>;
  admins(): Promise<Admin[]>;
  addAdmin(email: string, reason: string): Promise<Done>;
  disableAdmin(idAdmin: number, reason: string): Promise<Done>;
  /** admin_delete_admin: gone from the list and refused at once; never support@fasolya.com (ADMIN_KEPT) or oneself. */
  deleteAdmin(idAdmin: number, reason: string): Promise<Done>;
  alertEmails(): Promise<AlertEmail[]>;
  addAlertEmail(email: string, reason: string): Promise<Done>;
  removeAlertEmail(idEmail: number, reason: string): Promise<Done>;
  actions(offset: number): Promise<Paged<AdminAction>>;
}

export type AdminServices = { auth: AdminAuth; db: AdminDb; push: PushService };
