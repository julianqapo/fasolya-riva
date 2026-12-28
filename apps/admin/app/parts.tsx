// apps/admin/app/parts.tsx — the parts every admin page draws the same way (STRICT SCREEN RULES 28: one look for one thing):
// nothing to show, could not load, a list of rows (the tablet's and phone's form of a table), a row, a titled section, and a
// line of "what: value". Drawn once here, as the customer app's ui.tsx. Props in, callbacks out; no data access.
import type { ReactNode } from "react";
import { AnimatePresence } from "motion/react";
import { ChevronLeft, ChevronRight, Inbox, TriangleAlert, type LucideIcon } from "lucide-react";
import { retryHelps } from "@fasolya/services/errors";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { StatusPill, type Tone } from "@fasolya/ui/components/StatusPill";
import { OBVIOUS } from "@fasolya/ui/help";
import styles from "./admin.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** Nothing to show: its icon and one line, centred in the part it fills (STRICT SCREEN RULES 23). */
export function Empty({ icon = Inbox, text }: { icon?: LucideIcon; text: string }) {
  return <div className={styles.empty}><Icon icon={icon} /><p>{text}</p></div>;
}

/** Could not load: why, and Try again when trying again can help (not for "you are not an admin"). */
export function Failed({ t, error, onRetry, touch }: { t: T; error: string; onRetry: () => void; touch: boolean }) {
  return (
    <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(error)}</p>
      {retryHelps(error) && <Button touch={touch} data-help={OBVIOUS} onClick={onRetry}>{t("try_again")}</Button>}</div>
  );
}

/** Placeholder shapes of `n` rows, where the rows will appear, gently pulsing. */
export function Placeholders({ n = 4, height = 20 }: { n?: number; height?: number }) {
  return <>{Array.from({ length: n }, (_, i) => <div key={i} className={styles.placeholder}><Skeleton height={height} radius={6} /></div>)}</>;
}

/** A section: its short grey title and its rows in one rounded group (STRICT SCREEN RULES 20). */
export function Section({ title, end, children }: { title: string; end?: ReactNode; children: ReactNode }) {
  return (
    <section className={styles.section}>
      <div className={styles.sectionHead}><h2 className={styles.sectionTitle}>{title}</h2>{end}</div>
      <div className={styles.group}>{children}</div>
    </section>
  );
}

/** One row of a list: its title, a line under it, what sits at its end; a button when it opens something. */
export function Row({ title, sub, end, onOpen, help, rtl, index = 0 }: { title: ReactNode; sub?: ReactNode; end?: ReactNode;
  onOpen?: () => void; help?: string; rtl: boolean; index?: number }) {
  const Next = rtl ? ChevronLeft : ChevronRight;
  const inside = <>
    <span className={styles.rowText}><span className={styles.rowTitle}>{title}</span>{sub && <span className={styles.sub}>{sub}</span>}</span>
    {end && <span className={styles.rowEnd}>{end}</span>}
    {onOpen && <span className={styles.chev}><Icon icon={Next} size={16} /></span>}
  </>;
  return (
    <ListRow index={Math.min(index, 10)}>
      {onOpen ? <button type="button" className={`${styles.row} ${styles.press}`} data-help={help ?? OBVIOUS} onClick={onOpen}>{inside}</button>
        : <div className={styles.row}>{inside}</div>}
    </ListRow>
  );
}

/** Rows that come and go with their animation (put Row elements inside). Pass `bare` inside a Section, which already draws `.group`. */
export function Rows({ children, bare = false }: { children: ReactNode; bare?: boolean }) {
  const inner = <AnimatePresence mode="popLayout" initial={false}>{children}</AnimatePresence>;
  return bare ? inner : <div className={styles.group}>{inner}</div>;
}

/** "What: value", one fact per line (STRICT SCREEN RULES 13). */
export function Line({ label, children }: { label: string; children: ReactNode }) {
  return <div className={styles.line}><span className={styles.key}>{label}</span><span className={styles.value}>{children}</span></div>;
}

/** A word in its coloured pill: a status, a severity, an alert kind. */
export function Pill({ tone, label }: { tone: Tone; label: string }) {
  return <StatusPill tone={tone} label={label} />;
}

/** How a business's status reads and its colour: paid green, free blue, unpaid red, closed grey. */
export const statusTone = (status: string): Tone => (status === "paid" ? "secondary" : status === "free" ? "primary" : status === "unpaid" ? "danger" : "highlight");
