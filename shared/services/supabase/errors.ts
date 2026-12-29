// shared/services/supabase/errors.ts — turns a Supabase failure into a DbError with the database's code (ERROR LAYERS
// RULE: fn_raise puts {"code": …} in the error's detail). A request that never reached the server is OFFLINE; one the database stopped for running too long is TIMEOUT; anything
// else is UNKNOWN, so the page always has a message and never shows raw text.
import { DbError, heardNoAnswer } from "../errors.ts";

type SupabaseFailure = { name?: string; message?: string; details?: string | null; code?: string; status?: number; statusCode?: string | number } | null | undefined;

const AUTH_LOGIN_AGAIN = new Set([
  "session_not_found", "session_expired", "bad_jwt", "no_authorization",
  "refresh_token_not_found", "refresh_token_already_used",
]);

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
  // postgrest-js catches DbError thrown inside accessToken() (deviceLogin) and turns it into { message: "DbError: ...", code: "" }.
  const wrapped = /^DbError:\s*(?:([A-Z]+(?:_[A-Z]+)*)(?=$|[\s:])|(\{.*\}))/.exec(e.message ?? "");
  if (wrapped) {
    if (wrapped[1] && (wrapped[1] === "OFFLINE" || wrapped[1] === "TIMEOUT" || /^[A-Z]+(_[A-Z]+)+$/.test(wrapped[1]))) {
      return new DbError(wrapped[1], e.message);
    }
    if (wrapped[2]) {
      try {
        const parsed = JSON.parse(wrapped[2]) as { code?: unknown };
        if (typeof parsed?.code === "string" && /^[A-Z]+(_[A-Z]+)+$/.test(parsed.code)) return new DbError(parsed.code, e.message);
      } catch { /* plain text message */ }
    }
  }
  // our own code without a detail: the shop PC's answer when it has no internet, or at its closed emergency door
  if (/^[A-Z]+(_[A-Z]+)+$/.test(e.code ?? "")) return new DbError(e.code!, e.message);
  // PostgREST / Auth / Storage expired or missing login: sign in again, never "Something went wrong"
  if (e.code === "PGRST301" || e.code === "PGRST302" || e.code === "PGRST303"
      || e.name === "AuthSessionMissingError"
      || (typeof e.code === "string" && AUTH_LOGIN_AGAIN.has(e.code))
      || (e.name === "StorageApiError" && (e.status === 401 || String(e.statusCode) === "401"))) {
    return new DbError("LOGIN_AGAIN", e.message);
  }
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
