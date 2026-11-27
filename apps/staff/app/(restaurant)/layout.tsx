"use client";
// apps/staff/app/(restaurant)/layout.tsx — the one business-type guard of the restaurant's own pages (CLAUDE.md section
// 1, Business types): a business of another type is told which address is theirs; the check lives only here.
import type { ReactNode } from "react";
import { useT } from "@fasolya/ui/language";
import { Button } from "@fasolya/ui/components/Button";
import { useSession } from "../session.tsx";
import styles from "../auth-gate.module.css";

export default function RestaurantPagesLayout({ children }: { children: ReactNode }) {
  const { session, signOut } = useSession();
  const t = useT();
  if (session && session.business.type !== "restaurant") {
    return (
      <div className={styles.screen} role="alert">
        <p>{t("wrong_type", { address: `${session.business.type}.fasolya.com` })}</p>
        <Button onClick={() => void signOut()}>{t("sign_out")}</Button>
      </div>
    );
  }
  return children;
}
