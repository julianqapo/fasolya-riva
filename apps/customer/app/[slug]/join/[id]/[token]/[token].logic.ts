// apps/customer/app/[slug]/join/[id]/[token]/[token].logic.ts — what a table's QR code opens:
// go.fasolya.com/<slug>/join/<bill>/<code> (join_table: HOW A CUSTOMER JOINS A BILL). Signed in, it joins that bill at
// once (join_reservation through the cloud API: scanning twice is harmless; joining ends any other table) and opens the
// table page; a closed bill or a wrong code says so (NOT_FOUND). Data only through useCustomerServices().
"use client";
import { useCallback, useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useCustomerServices } from "@fasolya/services/customer-services";
import { errorCode } from "@fasolya/services/errors";

const KNOWN = ["OFFLINE", "TIMEOUT", "LOGIN_AGAIN", "NOT_FOUND", "BUSINESS_CLOSED", "SUBSCRIPTION_EXPIRED", "NO_PERMISSION", "CUSTOMER_INACTIVE"];
export const joinErrorKey = (code: string) => (KNOWN.includes(code) ? `error.${code}` : "error.UNKNOWN");

export function useJoin(slug: string, idReservation: number, token: string) {
  const { place, table } = useCustomerServices();
  const router = useRouter();
  const [error, setError] = useState<string | null>(null);
  const tried = useRef(false);
  const join = useCallback(async () => {
    setError(null);
    try {
      const p = await place.get(slug);
      if (!p) { setError(joinErrorKey("NOT_FOUND")); return; }
      await table.join(p.id, idReservation, token);
      router.replace(`/${slug}/table`);
    } catch (e) { setError(joinErrorKey(errorCode(e))); }
  }, [place, table, router, slug, idReservation, token]);
  useEffect(() => { if (!tried.current) { tried.current = true; void join(); } }, [join]);
  return { error, retry: join, toPlace: () => router.replace(`/${slug}`) };
}
export type JoinState = ReturnType<typeof useJoin>;
