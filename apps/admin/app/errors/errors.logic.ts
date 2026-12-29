"use client";
// apps/admin/app/errors/errors.logic.ts — the Errors page's state: what went wrong in every business, counted by error code and
// business over the last 24 hours, 7 or 30 days (admin_list_errors: the database groups, sorts, counts and pages), only the
// critical or warning ones, a search; the group picked opens its last 20 rows (admin_error_rows, with useRecord: a late answer
// never shows under another group). Reads only, through useAdminServices(). No JSX.
import { useEffect, useState } from "react";
import { useAdminServices } from "@fasolya/services/admin-services";
import type { ErrorGroup, ErrorPeriod, ErrorSeverity, ErrorSort } from "@fasolya/services/admin";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { Sort } from "@fasolya/ui/components/Table";
import { useRecord } from "@fasolya/ui/record";
import { usePaged } from "../paged.ts";
import { useOnReturn } from "../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

const KNOWN = ["NO_PERMISSION", "EMAIL_LOGIN_NEEDED", "LOGIN_AGAIN", "INVALID_VALUE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
export type Group = ErrorGroup & { id: string };
/** A group's own name: its code and its business (none: a failure of no one business). */
const groupId = (g: ErrorGroup) => `${g.error_code}|${g.id_business ?? ""}`;

export function useErrors(t: T) {
  const { db } = useAdminServices();
  const [period, setPeriod] = useState<ErrorPeriod>("24h");
  const [severity, setSeverity] = useState<ErrorSeverity>("all");
  const [search, setSearch] = useState("");
  const [debouncedSearch, setDebouncedSearch] = useState("");
  useEffect(() => {
    const trimmed = search.trim();
    const h = setTimeout(() => setDebouncedSearch(trimmed), trimmed ? 300 : 0);
    return () => clearTimeout(h);
  }, [search]);
  const [sort, setSort] = useState<Sort>({ by: "last_at", descending: true });   // the newest first, its arrow from the first load
  const query = { period, severity, search: debouncedSearch, sort: sort.by as ErrorSort, descending: sort.descending };
  const list = usePaged(query, (offset) => db.errors({ ...query, offset }).then((p) => ({ ...p, rows: p.rows.map((g) => ({ ...g, id: groupId(g) })) })), errorKey);

  const [picked, setPicked] = useState<Group | null>(null);
  // the rows of the group picked, over the period it was picked in
  const rows = useRecord(picked ? `${picked.id}|${period}` : null, () =>
    withTimeout(db.errorRows({ code: picked!.error_code, idBusiness: picked!.id_business, period })));
  useOnReturn(() => { list.reload(); if (picked) void rows.reload(); });
  return {
    period, setPeriod, severity, setSeverity, search, setSearch, sort, setSort,
    groups: list.rows as Group[], critical: list.data?.critical ?? null, loading: list.loading, loadError: list.error, retry: list.retry, paging: list.paging(t),
    picked, open: setPicked, close: () => setPicked(null),
    detail: rows.data, detailLoading: rows.loading, detailError: rows.error ? errorKey(errorCode(rows.error)) : null, detailRetry: () => void rows.retry(),
  };
}
export type ErrorsState = ReturnType<typeof useErrors>;
