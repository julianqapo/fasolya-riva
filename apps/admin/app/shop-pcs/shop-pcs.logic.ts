"use client";
// apps/admin/app/shop-pcs/shop-pcs.logic.ts — the Shop PCs page's state: every open business with a shop PC, or a PC waiting
// for its owner's approval, as a table read 20 at a time (admin_list_shop_pcs: the database filters, sorts and counts): all,
// only those with a problem (out of touch, stuck, a refused switch), or only those waiting; a search; the heading tapped.
// Read again every minute, quietly. Reads only, through useAdminServices(). No JSX.
import { useEffect, useState } from "react";
import { useAdminServices } from "@fasolya/services/admin-services";
import type { ShopPcShow, ShopPcSort } from "@fasolya/services/admin";
import type { Sort } from "@fasolya/ui/components/Table";
import { usePaged } from "../paged.ts";
import { useOnReturn } from "../on-return.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;

const KNOWN = ["NO_PERMISSION", "EMAIL_LOGIN_NEEDED", "LOGIN_AGAIN", "INVALID_VALUE", "TIMEOUT", "OFFLINE"];
export const errorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export function useShopPcs(t: T) {
  const { db } = useAdminServices();
  const [show, setShow] = useState<ShopPcShow>("all");
  const [search, setSearch] = useState("");
  const [debouncedSearch, setDebouncedSearch] = useState("");
  useEffect(() => {
    const trimmed = search.trim();
    const h = setTimeout(() => setDebouncedSearch(trimmed), trimmed ? 300 : 0);
    return () => clearTimeout(h);
  }, [search]);
  const [sort, setSort] = useState<Sort>({ by: "pc_seen_at", descending: false });   // the PC silent longest first
  const query = { show, search: debouncedSearch, sort: sort.by as ShopPcSort, descending: sort.descending };
  const list = usePaged(query, (offset) => db.shopPcs({ ...query, offset }), errorKey);
  const { reload } = list;
  useEffect(() => { const h = setInterval(reload, 60_000); return () => clearInterval(h); }, [reload]);
  useOnReturn(reload);
  return {
    show, setShow, search, setSearch, sort, setSort,
    rows: list.rows, problems: list.data?.problems ?? null, waiting: list.data?.waiting ?? null,
    loading: list.loading, loadError: list.error, retry: list.retry, paging: list.paging(t),
  };
}
export type ShopPcsState = ReturnType<typeof useShopPcs>;
