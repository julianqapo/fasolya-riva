"use client";
// apps/admin/app/overview/overview.logic.ts — the Overview's state: four parts read on their own, so one that fails never
// hides the others: the businesses counted (admin_business_counts; all, or one business type), the backups
// (admin_list_backups: the newest, and missing when none came in 26 hours), the alerts (admin_list_alerts: the unseen count
// and the newest five) and the shop PCs with a problem (admin_list_shop_pcs: its problems count). Read again every minute.
// Reads only, through useAdminServices(). No JSX.
import { useCallback, useEffect, useRef, useState } from "react";
import { useAdminServices } from "@fasolya/services/admin-services";
import type { AlertPage, Backups, Counts } from "@fasolya/services/admin";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import { useOnReturn } from "../on-return.ts";

const KNOWN = ["NO_PERMISSION", "EMAIL_LOGIN_NEEDED", "LOGIN_AGAIN", "INVALID_VALUE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

/** One part's read: its answer, why it failed, and Try again. A quiet read again keeps what is on screen. */
function usePart<A>(read: () => Promise<A>) {
  const [data, setData] = useState<A | null>(null);
  const [error, setError] = useState<string | null>(null);
  const asked = useRef(0);
  const hasData = useRef(false);
  const readNow = useRef(read);
  readNow.current = read;
  const load = useCallback((quiet: boolean) => {
    const n = ++asked.current;
    if (!quiet) { hasData.current = false; setData(null); setError(null); }
    withTimeout(readNow.current()).then(
      (d) => { if (n === asked.current) { hasData.current = true; setData(d); setError(null); } },
      (e) => { if (n === asked.current && (!quiet || !hasData.current)) setError(errorKey(errorCode(e))); },
    );
  }, []);
  useEffect(() => {
    load(false);
    const h = setInterval(() => load(true), 60_000);
    return () => clearInterval(h);
  }, [load]);
  useOnReturn(() => load(true));
  return { data, error, retry: () => load(false) };
}

export function useOverview() {
  const { db } = useAdminServices();
  const [type, setType] = useState<string>("all");
  const counts = usePart<Counts>(() => db.counts());
  const backups = usePart<Backups>(() => db.backups());
  const alerts = usePart<AlertPage>(() => db.alerts({ show: "all", offset: 0 }));
  const pcs = usePart<{ problems: number; waiting: number }>(() => db.shopPcs({ show: "problem", search: "", sort: "pc_seen_at", descending: false, offset: 0 }));
  const shown = counts.data ? (type === "all" ? counts.data.all : counts.data.by_type[type] ?? null) : null;
  return { type, setType, types: counts.data ? Object.keys(counts.data.by_type) : [], counts, shown, backups, alerts, pcs };
}
export type OverviewState = ReturnType<typeof useOverview>;
