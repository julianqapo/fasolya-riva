// apps/admin/app/overview/overview.sections.tsx — the Overview's parts; each view arranges them: the business type switch, the
// businesses counted, the backups, the alerts and the shop PCs, each in its own card with its own title, its placeholders
// while it loads and its own Try again. Props in, callbacks out; no data access.
import type { ReactNode } from "react";
import Link from "next/link";
import { ArchiveRestore, Bell, CircleAlert, MonitorCog, Store } from "lucide-react";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { Icon } from "@fasolya/ui/components/Icon";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { formatNumber, type Language } from "@fasolya/ui/i18n";
import { Empty, Failed, Line, Placeholders } from "../parts.tsx";
import { size, when } from "../format.ts";
import type { OverviewState } from "./overview.logic.ts";
import styles from "./overview.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: OverviewState; touch: boolean };

/** All types, or one: the counts follow it. */
export function TypeStrip({ t, s }: Pick<P, "t" | "s">) {
  const tiles = ["all", ...s.types].map((id) => ({ id, label: t(id === "all" ? "type.all" : `type.${id}`) }));
  return <TileStrip label={t("type.label")} data-help="overview-type" tiles={tiles} selected={s.type} onPick={(id) => s.setType(String(id))} />;
}

function Card({ icon, title, more, children }: { icon: typeof Store; title: string; more?: ReactNode; children: ReactNode }) {
  return (
    <section className={styles.card}>
      <header className={styles.cardHead}><span className={styles.cardIcon}><Icon icon={icon} size={16} /></span><h2 className={styles.cardTitle}>{title}</h2>{more}</header>
      <div className={styles.cardBody}>{children}</div>
    </section>
  );
}

const COUNTS = ["total", "paid", "free", "unpaid", "closed", "active", "signed_up_7d", "signed_up_30d"] as const;

/** The businesses counted: one tile per number, for all types or the one chosen. */
export function CountsCard({ t, language, s, touch }: P) {
  const c = s.counts;
  return (
    <Card icon={Store} title={t("counts.title")} more={<Link className={styles.more} href="/businesses/" data-help="open-businesses">{t("open")}</Link>}>
      {c.error ? <Failed t={t} error={c.error} onRetry={c.retry} touch={touch} /> : (
        <div className={styles.numbers}>
          {COUNTS.map((k) => (
            <div key={k} className={`${styles.number} ${k === "unpaid" && (s.shown?.unpaid ?? 0) > 0 ? styles.warn : ""}`}>
              {s.shown ? <b>{formatNumber(s.shown[k], language)}</b> : <Skeleton width={40} height={22} radius={6} />}
              <span>{t(`counts.${k}`)}</span>
            </div>
          ))}
        </div>
      )}
    </Card>
  );
}

/** The backups: the newest, red when none came in 26 hours, and the last five. */
export function BackupsCard({ t, language, s, touch }: P) {
  const b = s.backups;
  return (
    <Card icon={ArchiveRestore} title={t("backups.title")}>
      {b.error ? <Failed t={t} error={b.error} onRetry={b.retry} touch={touch} /> : !b.data ? <Placeholders n={3} /> : (
        <>
          <p className={`${styles.state} ${b.data.missing ? styles.bad : styles.good}`} role={b.data.missing ? "alert" : undefined}>
            {b.data.missing && <Icon icon={CircleAlert} size={16} />}
            {b.data.missing ? t("backups.missing") : t("backups.latest", { when: when(b.data.latest_at, language, t) })}</p>
          {b.data.rows.length === 0 ? <Empty text={t("backups.none")} /> : b.data.rows.slice(0, 5).map((r) => (
            <Line key={r.id} label={when(r.finished_at, language, t)}><span dir="ltr">{r.name}</span> · {size(r.size_bytes, language)}</Line>
          ))}
        </>
      )}
    </Card>
  );
}

/** The alerts: how many are unseen and the newest five. */
export function AlertsCard({ t, language, s, touch }: P) {
  const a = s.alerts;
  return (
    <Card icon={Bell} title={t("alerts.title")} more={<Link className={styles.more} href="/alerts/" data-help="open-alerts">{t("open")}</Link>}>
      {a.error ? <Failed t={t} error={a.error} onRetry={a.retry} touch={touch} /> : !a.data ? <Placeholders n={3} /> : (
        <>
          <p className={`${styles.state} ${a.data.unseen ? styles.bad : styles.good}`}>{t("alerts.unseen", { n: formatNumber(a.data.unseen, language) })}</p>
          {a.data.rows.length === 0 ? <Empty text={t("alerts.none")} /> : a.data.rows.slice(0, 5).map((r) => (
            <Line key={r.id} label={t(`alert.${r.kind}`)}>{r.business_name ?? t("alert.everywhere")} · {when(r.last_at, language, t)}</Line>
          ))}
        </>
      )}
    </Card>
  );
}

/** The shop PCs: how many have a problem and how many wait for their owner's approval. */
export function PcsCard({ t, language, s, touch }: P) {
  const p = s.pcs;
  return (
    <Card icon={MonitorCog} title={t("pcs.title")} more={<Link className={styles.more} href="/shop-pcs/" data-help="open-pcs">{t("open")}</Link>}>
      {p.error ? <Failed t={t} error={p.error} onRetry={p.retry} touch={touch} /> : !p.data ? <Placeholders n={2} /> : (
        <>
          <Line label={t("pcs.problems")}><span className={p.data.problems ? styles.badText : undefined}>{formatNumber(p.data.problems, language)}</span></Line>
          <Line label={t("pcs.waiting")}>{formatNumber(p.data.waiting, language)}</Line>
        </>
      )}
    </Card>
  );
}
