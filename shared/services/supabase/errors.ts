// shared/services/supabase/errors.ts — turns a Supabase failure into a DbError with the database's code (ERROR LAYERS
// RULE: fn_raise puts {"code": …} in the error's detail). A request that never reached the server is OFFLINE; one the database stopped for running too long is TIMEOUT; anything
// else is UNKNOWN, so the page always has a message and never shows raw text.
import { DbError, heardNoAnswer } from "../errors.ts";

type SupabaseFailure = { name?: string; message?: string; details?: string | null; code?: string; status?: number } | null | undefined;

export function toDbError(e: SupabaseFailure): DbError {
  if (!e) return new DbError("UNKNOWN");
  try {
    const detail = e.details ? JSON.parse(e.details) as { code?: unknown; table?: unknown; id?: unknown } : null;
    if (detail && typeof detail.code === "string") {
      return new DbError(detail.code, e.message, {
        table: typeof detail.table === "string" ? detail.table : undefined,
        id: typeof detail.id === "number" && Number.isSafeInteger(detail.id) ? detail.id : undefined,
      });
    }
  } catch { /* a detail that is not ours */ }
  // our own code without a detail: the shop PC's answer when it has no internet, or at its closed emergency door
  if (/^[A-Z]+(_[A-Z]+)+$/.test(e.code ?? "")) return new DbError(e.code!, e.message);
  // PostgREST / Auth expired or missing login: sign in again, never "Something went wrong"
  if (e.code === "PGRST301" || e.code === "PGRST303" || e.name === "AuthSessionMissingError") return new DbError("LOGIN_AGAIN", e.message);
  // PostgREST .single() found 0 rows: missing record, never "Something went wrong"
  if (e.code === "PGRST116") return new DbError("NOT_FOUND", e.message);
  // the database stopped the call because it ran too long (57014: its statement timeout), so nothing was saved: to the
  // person it is a server that did not answer in time. Before: "Something went wrong" on a slow day (2026-12-07, adding a product)
  if (e.code === "57014") return new DbError("TIMEOUT", e.message);
  // @supabase/auth-js creates AuthRetryableFetchError for both real network failures (status 0/missing) and HTTP 5xx (including
  // a cloud-mode shop PC returning 502 CLOUD_UNREACHABLE). Only a real no-answer (status 0/missing) is OFFLINE + heardNoAnswer().
  if (e.name === "AuthRetryableFetchError") {
    try {
      const parsed = e.message ? JSON.parse(e.message) as { code?: unknown } : null;
      if (typeof parsed?.code === "string" && /^[A-Z]+(_[A-Z]+)+$/.test(parsed.code)) return new DbError(parsed.code, e.message);
    } catch { /* plain text message */ }
    if (!e.status || e.status === 0) { heardNoAnswer(); return new DbError("OFFLINE", e.message); }
    return new DbError(e.status === 504 ? "TIMEOUT" : "UNKNOWN", e.message);
  }
  // no answer at all: also told to whoever listens (onNoAnswer: the staff app asks its shop PC at once)
  if (/fetch|network|load failed/i.test(e.message ?? "")) { heardNoAnswer(); return new DbError("OFFLINE", e.message); }
  return new DbError("UNKNOWN", e.message);
}
