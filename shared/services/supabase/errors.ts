// shared/services/supabase/errors.ts — turns a Supabase failure into a DbError with the database's code (ERROR LAYERS
// RULE: fn_raise puts {"code": …} in the error's detail; the shop PC adds the bill a refusal is about). A request that never reached the server is OFFLINE; anything
// else is UNKNOWN, so the page always has a message and never shows raw text.
import { DbError } from "../errors.ts";

type SupabaseFailure = { message?: string; details?: string | null; code?: string; status?: number } | null | undefined;

export function toDbError(e: SupabaseFailure): DbError {
  if (!e) return new DbError("UNKNOWN");
  try {
    const detail = e.details ? JSON.parse(e.details) as { code?: unknown; id_reservation?: unknown } : null;
    if (detail && typeof detail.code === "string") {
      const err = new DbError(detail.code, e.message);
      if (Number.isSafeInteger(detail.id_reservation)) err.bill = detail.id_reservation as number;
      return err;
    }
  } catch { /* a detail that is not ours */ }
  if (/fetch|network|load failed/i.test(e.message ?? "")) return new DbError("OFFLINE", e.message);
  return new DbError("UNKNOWN", e.message);
}
