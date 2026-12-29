"use client";
// apps/admin/app/alerts/alerts.logic.ts — the Alerts page's state: what the alert job raised (a critical error, a silent shop
// PC, a stuck sync, a nightly job that did not run, a push not sent, a missing backup), newest first, 20 at a time
// (admin_list_alerts), all or only those not seen yet. The alerts shown are marked seen once they are on screen
// (admin_mark_alerts_seen), and the menu's count is read again. Through useAdminServices(). No JSX.
import { useEffect, useRef, useState } from "react";
import { useAdminServices } from "@fasolya/services/admin-services";
import type { Alert } from "@fasolya/services/admin";
import type { Sort } from "@fasolya/ui/components/Table";
import { usePaged } from "../paged.ts";
import { refreshUnseen, useUnseen } from "../admin-shell.tsx";
import { useOnReturn } from "../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

const KNOWN = ["NO_PERMISSION", "EMAIL_LOGIN_NEEDED", "LOGIN_AGAIN", "INVALID_VALUE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");
/** The database gives the alerts newest first and takes no other order (admin_list_alerts). */
export const SORT: Sort = { by: "last_at", descending: true };

export function useAlerts(t: T) {
  const { db } = useAdminServices();
  const [show, setShow] = useState<"all" | "unseen">("all");
  const list = usePaged({ show }, (offset) => db.alerts({ show, offset }), errorKey);
  const { reload } = list;
  const liveUnseen = useUnseen();
  useEffect(() => { const h = setInterval(reload, 60_000); return () => clearInterval(h); }, [reload]);
  useOnReturn(reload);
  // the unseen ones shown are marked seen once (a failure is left: they stay unseen and are marked the next time)
  const marked = useRef(new Set<number>());
  const rows = list.rows as Alert[];
  useEffect(() => {
    const ids = rows.filter((a) => !a.seen_at && !marked.current.has(a.id)).map((a) => a.id);
    if (!ids.length) return;
    ids.forEach((id) => marked.current.add(id));
    db.markSeen(ids).then(refreshUnseen, () => ids.forEach((id) => marked.current.delete(id)));
  }, [rows, db]);
  return { show, setShow, rows, unseen: liveUnseen ?? list.data?.unseen ?? null, loading: list.loading, loadError: list.error, retry: list.retry,
    paging: list.paging(t), isNew: (a: Alert) => !a.seen_at };
}
export type AlertsState = ReturnType<typeof useAlerts>;
