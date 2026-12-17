// shared/services/supabase/errors.ts — turns a Supabase failure into a DbError with the database's code (ERROR LAYERS
// RULE: fn_raise puts {"code": …} in the error's detail). A request that never reached the server is OFFLINE; one the database stopped for running too long is TIMEOUT; anything
// else is UNKNOWN, so the page always has a message and never shows raw text.
import { DbError, heardNoAnswer } from "../errors.ts";

type SupabaseFailure = { name?: string; message?: string; details?: string | null; code?: string; status?: number } | null | undefined;

export function toDbError(e: SupabaseFailure): DbError {
  if (!e) return new DbError("UNKNOWN");
  try {
    const detail = e.details ? JSON.parse(e.details) as { code?: unknown } : null;
    if (detail && typeof detail.code === "string") {
      const err = new DbError(detail.code, e.message);
      // fn_raise's own SQLSTATE (check_violation): the database refused and undid the call. The shop PC's own answers come in the
      // same shape with their code here too ("its database is busy", "the cloud cannot be reached"), and those prove nothing
      err.refused = e.code === "23514";
      return err;
    }
  } catch { /* a detail that is not ours */ }
  // our own code without a detail: the shop PC's answer when it has no internet, or at its closed emergency door
  if (/^[A-Z]+(_[A-Z]+)+$/.test(e.code ?? "")) return new DbError(e.code!, e.message);
  // the email login's library: no answer, or a server that failed before it read the request
  // the database stopped the call because it ran too long (57014: its statement timeout), so nothing was saved: to the
  // person it is a server that did not answer in time. Before: "Something went wrong" on a slow day (2026-12-07, adding a product)
  if (e.code === "57014") return new DbError("TIMEOUT", e.message);
  // no answer at all: also told to whoever listens (onNoAnswer: the staff app asks its shop PC at once)
  if (e.name === "AuthRetryableFetchError" || /fetch|network|load failed/i.test(e.message ?? "")) { heardNoAnswer(); return new DbError("OFFLINE", e.message); }
  return new DbError("UNKNOWN", e.message);
}
