// shared/services/supabase/errors.ts — turns a Supabase failure into a DbError with the database's code (ERROR LAYERS
// RULE: fn_raise puts {"code": …} in the error's detail). A request that never reached the server is OFFLINE; anything
// else is UNKNOWN, so the page always has a message and never shows raw text.
import { DbError } from "../errors.ts";

type SupabaseFailure = { message?: string; details?: string | null; code?: string; status?: number } | null | undefined;

export function toDbError(e: SupabaseFailure): DbError {
  if (!e) return new DbError("UNKNOWN");
  try {
    const detail = e.details ? JSON.parse(e.details) as { code?: unknown } : null;
    if (detail && typeof detail.code === "string") return new DbError(detail.code, e.message);
  } catch { /* a detail that is not ours */ }
  if (/fetch|network|load failed/i.test(e.message ?? "")) return new DbError("OFFLINE", e.message);
  return new DbError("UNKNOWN", e.message);
}
