"use client";
// apps/staff/app/print-problem.tsx — "Printer problem: table 5's order didn't print", a line under the top bar of every
// signed-in staff screen (CLAUDE.md section 2, Printing): the bills with a line still not printed a minute after it was sent
// whose section has a printer, and the bills and receipts the bills printer has not printed a minute after they were asked
// for (list_print_problems, BILL PRINT RULE), each with its own words. It asks every 30 seconds and leaves by itself once they print.
// Why: a ticket the printer never took (paper out, printer off) is a dish billed but never cooked, and the kitchen cannot
// notice a ticket that never came.
import { useCallback, useEffect, useRef, useState } from "react";
import { Printer } from "lucide-react";
import { useServices } from "@fasolya/services/services";
import type { PrintProblems } from "@fasolya/services/printers";
import { Icon } from "@fasolya/ui/components/Icon";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { useT, useLanguage } from "@fasolya/ui/language";
import { formatNumber } from "@fasolya/ui/i18n";
import { useSession } from "./session.tsx";
import { useOnReturn } from "./on-return.ts";
import styles from "./print-problem.module.css";

export function PrintProblem() {
  const t = useT();
  const { language } = useLanguage();
  const { printers } = useServices().db;
  const { session } = useSession();
  const who = session ? `${session.idBusiness}:${session.idStaff}` : null;
  const [p, setP] = useState<PrintProblems | null>(null);
  const asked = useRef(0);
  const ask = useCallback(() => {
    if (!who) return;
    const n = ++asked.current;
    void printers.problems().then((x) => { if (n === asked.current) setP(x); }, () => undefined);   // a failed look keeps the last
  }, [printers, who]);
  useEffect(() => {
    asked.current++;
    if (!who) { setP(null); return; }
    setP(null);
    ask();
    const id = setInterval(ask, 30_000);
    return () => { asked.current++; clearInterval(id); };
  }, [who, ask]);
  useOnReturn(ask);
  const first = p?.bills[0];
  const where = first ? (first.place !== null ? t("print_problem.table", { n: formatNumber(first.place, language) }) : t(`value.${first.orderType}`)) : "";
  return (
    <Reveal show={!!first}>
      <p className={styles.line} role="alert">
        <Icon icon={Printer} size={16} />
        <span>{t(first?.what === "bill" ? "print_problem.bill" : first?.what === "receipt" ? "print_problem.receipt" : "print_problem.line", { where })}{p && p.total > 1 && ` ${t("print_problem.more", { n: formatNumber(p.total - 1, language) })}`}</span>
      </p>
    </Reveal>
  );
}
