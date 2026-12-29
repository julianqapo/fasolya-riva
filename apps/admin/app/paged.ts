"use client";
// apps/admin/app/paged.ts — one table read 20 at a time, the same way on every admin page (STRICT SCREEN RULES 18; ONE RECORD,
// ITS OWN ANSWER, CLAUDE.md section 9): a filter, search or sort switched empties the list to its placeholders until its own
// rows come; only the newest request may answer; the next 20 join only the list they were asked for (joinPage, so a row that
// slid between two pages shows once); "Try again" after a failed next 20 asks for them again, never by itself. No JSX.
import { useCallback, useEffect, useRef, useState } from "react";
import { errorCode, withTimeout } from "@fasolya/services/errors";
import type { Paging } from "@fasolya/ui/components/Table";
import { joinPage, keepJoined, readKeeping } from "@fasolya/ui/table-pages";

type Page<R> = { rows: R[]; total: number };

export function usePaged<P extends Page<{ id: unknown }>>(query: unknown, read: (offset: number) => Promise<P>,
  errorKey: (code: string) => string) {
  type R = P["rows"][number];
  const key = JSON.stringify(query);
  const [page, setPage] = useState<{ key: string; data: P } | null>(null);
  const [failed, setFailed] = useState<{ key: string; error: string } | null>(null);
  const [more, setMore] = useState<{ loading: boolean; error: string | null }>({ loading: false, error: null });
  const asked = useRef(0);
  const readNow = useRef(read);
  readNow.current = read;
  const keyNow = useRef(key);
  keyNow.current = key;
  const held = useRef<R[]>([]);
  const pageRef = useRef<{ key: string; data: P } | null>(null);
  const moreBusy = useRef(false);

  const load = useCallback((k: string, quiet: boolean, keep: number) => {
    const n = ++asked.current;
    moreBusy.current = false;
    const hasMine = pageRef.current?.key === k;
    if (!quiet) { pageRef.current = null; held.current = []; setPage(null); setFailed(null); }
    setMore({ loading: false, error: null });
    const want = quiet && hasMine ? keep : 0;
    readKeeping<R, P>((offset) => withTimeout(readNow.current(offset)), want)
      .then((data) => {
        if (n !== asked.current) return;
        const next = quiet && pageRef.current?.key === k ? keepJoined(data, held.current, want) : data;
        held.current = next.rows;
        pageRef.current = { key: k, data: next };
        setPage({ key: k, data: next });
        setFailed(null);
      }, (e) => {
        if (n === asked.current && (!quiet || pageRef.current?.key !== k)) {
          setFailed({ key: k, error: errorKey(errorCode(e)) });
        }
      });
  }, [errorKey]);
  useEffect(() => { load(key, false, 0); }, [key, load]);

  const retry = useCallback(() => load(keyNow.current, false, 0), [load]);
  const reload = useCallback(() => load(keyNow.current, true, held.current.length), [load]);
  const mine = page?.key === key ? page.data : null;
  const onMore = useCallback(() => {
    if (!mine || moreBusy.current || mine.rows.length >= mine.total) return;
    const k = keyNow.current, n = asked.current;
    moreBusy.current = true;
    setMore({ loading: true, error: null });
    withTimeout(readNow.current(mine.rows.length)).then((next) => {
      if (n !== asked.current || k !== keyNow.current) return;
      const data = joinPage(held.current, next);
      held.current = data.rows;
      pageRef.current = { key: k, data };
      setPage({ key: k, data });
      moreBusy.current = false;
      setMore({ loading: false, error: null });
    }, (e) => {
      if (n === asked.current) {
        moreBusy.current = false;
        setMore({ loading: false, error: errorKey(errorCode(e)) });
      }
    });
  }, [mine, errorKey]);

  return {
    data: mine,
    rows: (mine?.rows ?? []) as R[],
    loading: !mine && failed?.key !== key,
    error: failed?.key === key ? failed.error : null,
    /** From nothing (Try again after a failure). */
    retry,
    /** Quietly, keeping as many rows as the screen holds (after a change). */
    reload,
    paging: (t: (k: string) => string): Paging => ({ loaded: mine?.rows.length ?? 0, total: mine?.total ?? 0, loadingMore: more.loading,
      onMore, failed: more.error ? t(more.error) : null }),
  };
}
