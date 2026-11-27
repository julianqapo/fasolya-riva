// shared/services/logs.ts — what the Activity log page (and the Dashboard's latest changes) need from the database: the
// change history (log): who changed what and when. Read only: the log is append-only and written by the database
// functions alone (fn_log). Who sees which rows is the database's (LOG READ RULE: the owner and view_reports staff every
// row, other staff only their own actions). The page knows only this interface.

export type LogAction = "insert" | "update" | "delete";
/** Who made a change: a staff member (or the owner), or the system (the nightly check: id null). */
export type LogActor = { id: number | null; name: string | null; isOwner: boolean };
/** One change. `details`: what the database wrote: a field's new value, or {old_value, new_value} when it changed. */
export type LogEntry = { id: number; table: string; recordId: number | null; action: LogAction; details: Record<string, unknown>;
  who: LogActor; at: Date };
export type LogPerson = { id: number; name: string; isOwner: boolean };

/** Which rows: since when (null: all), whose (a staff id, "system", or null: everyone), which table (null: all), and
 *  older than an id (null: the newest) for the next page. */
export type LogQuery = { from: Date | null; who: number | "system" | null; table: string | null; before: number | null; limit: number };

export interface LogsDb {
  /** Newest first. */
  list(q: LogQuery): Promise<LogEntry[]>;
  /** The people who may appear in the log, for the filter. */
  people(): Promise<LogPerson[]>;
}

/** A changed field, read from a details value: {old_value, new_value} gives both; anything else is the value saved. */
export function fieldChange(v: unknown): { old: unknown; now: unknown; changed: boolean } {
  if (v && typeof v === "object" && !Array.isArray(v) && "new_value" in v) {
    const o = v as { old_value?: unknown; new_value: unknown };
    return { old: o.old_value ?? null, now: o.new_value, changed: true };
  }
  return { old: null, now: v, changed: false };
}
