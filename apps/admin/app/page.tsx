"use client";
// apps/admin/app/page.tsx — admin.fasolya.com/ itself: goes on to the Overview (signed out, the guard sends the login first).
import { useEffect } from "react";
import { useRouter } from "next/navigation";

export default function Home() {
  const router = useRouter();
  useEffect(() => { router.replace("/overview/"); }, [router]);
  return null;
}
