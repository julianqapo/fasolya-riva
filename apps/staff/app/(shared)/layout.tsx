"use client";
// apps/staff/app/(shared)/layout.tsx — the business-type check of the shared pages (CLAUDE.md section 1, Business
// types): the login itself is checked once for the whole app (auth-gate.tsx). An account of another business type is
// told which address is theirs (a business's type never changes).
import type { ReactNode } from "react";
import { useT } from "@fasolya/ui/language";
import { Button } from "@fasolya/ui/components/Button";
import { useSession } from "../session.tsx";
import { APP_TYPE } from "../../business-types/current.ts";
import styles from "../auth-gate.module.css";

export default function SharedPagesLayout({ children }: { children: ReactNode }) {
  const { session, signOut } = useSession();
  const t = useT();
  if (session && session.business.type !== APP_TYPE) {
    return (
      <div className={styles.screen} role="alert">
        <p>{t("wrong_type", { address: `${session.business.type}.fasolya.com` })}</p>
        <Button onClick={() => void signOut()}>{t("sign_out")}</Button>
      </div>
    );
  }
  return children;
}
