// apps/customer/app/[slug]/join/[id]/[token]/[token].logic.ts — what a table's QR code opens:
// go.fasolya.com/<slug>/join/<bill>/<code> (join_table: HOW A CUSTOMER JOINS A BILL). Signed in, it joins that bill at
// once (join_reservation through the cloud API: scanning twice is harmless; joining ends any other table) and opens the
// table page; a closed bill or a wrong code says so (NOT_FOUND). Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { errorCode, retryHelps } from "@fasolya/services/errors";
import { useWhenOnline } from "../../../../online.ts";

const KNOWN = ["OFFLINE", "TIMEOUT", "LOGIN_AGAIN", "NOT_FOUND", "BUSINESS_CLOSED", "SUBSCRIPTION_EXPIRED", "NO_PERMISSION", "CUSTOMER_INACTIVE"];
export const joinErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export function useJoin(slug: string, idReservation: number, token: string) {
  const { place, table } = useCustomerServices();
  const router = useRouter();
  const [error, setError] = useState<string | null>(null);
  const asked = useRef(0);
  const join = useCallback(async () => {
    const n = ++asked.current;
    setError(null);
    try {
      const p = await place.get(slug);
      if (n !== asked.current) return;
      if (!p) { setError(joinErrorKey("NOT_FOUND")); return; }
      await table.join(p.id, idReservation, token);
      if (n !== asked.current) return;
      router.replace(`/${slug}/table`);
    } catch (e) { if (n === asked.current) setError(joinErrorKey(errorCode(e))); }
  }, [place, table, router, slug, idReservation, token]);
  useEffect(() => { void join(); return () => { asked.current++; }; }, [join]);
  useWhenOnline(!!error && retryHelps(error), () => void join());
  return { error, retry: join, toPlace: () => router.replace(`/${slug}`) };
}
export type JoinState = ReturnType<typeof useJoin>;
