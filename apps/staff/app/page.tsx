"use client";
// apps/staff/app/page.tsx — the app's own address (/): goes to the business type's home page; a device that is not
// signed in is sent on to the login page by the guard (auth-gate.tsx). Logged out, <type>.fasolya.com will show the
// type's product page and sign-up here instead (CLAUDE.md section 1), when they are built.
import { useEffect } from "react";
import { useRouter } from "next/navigation";
import { restaurant } from "../business-types/restaurant.ts";

export default function Home() {
  const router = useRouter();
  useEffect(() => { router.replace(restaurant.home); }, [router]);
  return null;
}
