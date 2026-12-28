// apps/admin/app/alerts/alerts.sections.tsx — the Alerts page's parts; each view arranges them: All or Not seen in the top bar;
// the alerts, newest first, as the shared Table (large screen) or one list (tablet, phone): what happened, where, how many
// times, when last, and whether the email and the push went out. Reads only. Props in; no data access.
import { Bell } from "lucide-react";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { loadedOf, PageEnd, Table, type Column } from "@fasolya/ui/components/Table";
import { formatNumber, type Language } from "@fasolya/ui/i18n";
import type { Alert } from "@fasolya/services/admin";
import { Empty, Failed, Pill, Placeholders, Row, Rows } from "../parts.tsx";
import { when } from "../format.ts";
import { SORT, type AlertsState } from "./alerts.logic.ts";
import styles from "./alerts.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: AlertsState; rtl: boolean };

export function ShowStrip({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  const tiles = [{ id: "all", label: t("show.all") },
    { id: "unseen", label: t("show.unseen"), count: s.unseen === null ? undefined : formatNumber(s.unseen, language) }];
  return <TileStrip label={t("show.label")} data-help="alert-show" tiles={tiles} selected={s.show} onPick={(id) => s.setShow(id as "all" | "unseen")} />;
}

const where = (t: T, a: Alert) => a.business_name ?? t("alert.everywhere");
/** Whether the email and the push went out: "Email · Push", or the words for none (NO BLANK VALUES). */
const sent = (t: T, a: Alert) => [a.email_sent_at && t("sent.email"), a.push_sent_at && t("sent.push")].filter(Boolean).join(" · ") || t("sent.none");
const columns = (t: T): Column[] => [{ id: "kind", label: t("col.kind") }, { id: "business", label: t("col.business") },
  { id: "times", label: t("col.times"), end: true }, { id: "last_at", label: t("col.last"), sortable: true }, { id: "sent", label: t("col.sent") }];

export function AlertTable({ t, language, s }: Omit<P, "rtl">) {
  if (s.loadError) return <Failed t={t} error={s.loadError} onRetry={s.retry} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={SORT} onSort={() => undefined} paging={s.paging}
      empty={!s.loading && s.rows.length === 0 && <Empty icon={Bell} text={t(s.show === "unseen" ? "empty.unseen" : "empty")} />}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={5}><Placeholders n={1} /></td></tr>)}
      {s.rows.map((a) => (
        <tr key={a.id}>
          <td><Pill tone={s.isNew(a) ? "danger" : "highlight"} label={t(`alert.${a.kind}`)} />{a.ref && <span className={styles.sub} dir="auto">{a.ref}</span>}</td>
          <td><span dir="auto">{where(t, a)}</span></td>
          <td className={`numeric ${styles.numEnd}`}>{formatNumber(a.times, language)}</td>
          <td className="numeric">{when(a.last_at, language, t)}</td>
          <td>{sent(t, a)}</td>
        </tr>
      ))}
    </Table>
  );
}

export function AlertList({ t, language, s, rtl }: P) {
  if (s.loadError) return <Failed t={t} error={s.loadError} onRetry={s.retry} touch />;
  if (!s.loading && s.rows.length === 0) return <Empty icon={Bell} text={t(s.show === "unseen" ? "empty.unseen" : "empty")} />;
  return (
    <>
      {s.paging.total > 0 && <div className={styles.listHead}><span className={styles.count}>{loadedOf(t, language, s.paging)}</span></div>}
      <Rows>
        {s.loading && <Placeholders n={4} />}
        {s.rows.map((a, i) => (
          <Row key={a.id} index={i} rtl={rtl} title={t(`alert.${a.kind}`)}
            sub={<><span dir="auto">{where(t, a)}</span> · {when(a.last_at, language, t)} · {t("times_short", { n: formatNumber(a.times, language) })} · {sent(t, a)}</>}
            end={s.isNew(a) ? <Pill tone="danger" label={t("new")} /> : undefined} />
        ))}
      </Rows>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}>{t("legend", { n: loadedOf(t, language, s.paging) })}</div>;
}
