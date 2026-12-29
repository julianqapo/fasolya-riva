// apps/admin/app/errors/errors.sections.tsx — the Errors page's parts; each view arranges them: 24 hours, 7 or 30 days, All ▾
// (severity) and the search in the top bar; the errors grouped by code and business as the shared Table (large screen) or
// one list (tablet, phone); the group picked in its window with its last 20 rows. Reads only. Props in; no data access.
import { Bug } from "lucide-react";
import { Modal } from "@fasolya/ui/components/Modal";
import { SearchField } from "@fasolya/ui/components/SearchField";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { ChipSelect, loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatNumber, type Language } from "@fasolya/ui/i18n";
import type { ErrorPeriod, ErrorSeverity } from "@fasolya/services/admin";
import { Empty, Failed, Pill, Placeholders, Row, Rows, Section } from "../parts.tsx";
import { when } from "../format.ts";
import type { ErrorsState, Group } from "./errors.logic.ts";
import styles from "./errors.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: ErrorsState; touch: boolean; rtl: boolean };

export function Tools({ t, s, wide = false }: Pick<P, "t" | "s"> & { wide?: boolean }) {
  const tiles = (["24h", "7d", "30d"] as const).map((id) => ({ id, label: t(`period.${id}`) }));
  return (
    <span className={styles.tools}>
      <TileStrip label={t("period.label")} data-help="err-period" tiles={tiles} selected={s.period} onPick={(id) => s.setPeriod(id as ErrorPeriod)} />
      <ChipSelect label={t("severity.label")} data-help="err-severity" value={s.severity} onChange={(v) => s.setSeverity(v as ErrorSeverity)}
        options={(["all", "critical", "warning"] as const).map((x) => ({ value: x, label: t(`severity.${x}`) }))} />
      <SearchField label={t("search")} value={s.search} onChange={s.setSearch} wide={wide} maxLength={100} />
    </span>
  );
}

const tone = (severity: string) => (severity === "critical" ? "danger" as const : "highlight" as const);
const where = (t: T, g: Group) => g.business_name ?? t("everywhere");
const columns = (t: T): Column[] => [{ id: "error_code", label: t("col.code"), sortable: true }, { id: "business", label: t("col.business"), sortable: true },
  { id: "severity", label: t("col.severity") }, { id: "times", label: t("col.times"), sortable: true, end: true }, { id: "last_at", label: t("col.last"), sortable: true }];

export function ErrTable({ t, language, s }: Omit<P, "touch" | "rtl">) {
  if (s.loadError) return <Failed t={t} error={s.loadError} onRetry={s.retry} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.loading && s.groups.length === 0 && <Empty icon={Bug} text={t("empty")} />}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={5}><Placeholders n={1} /></td></tr>)}
      {s.groups.map((g) => (
        <tr key={g.id} data-help="err-row" tabIndex={0} onClick={() => s.open(g)}
          onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.open(g); } }}>
          <td><b dir="ltr">{g.error_code}</b>{g.last_message && <span className={styles.sub} dir="auto">{g.last_message}</span>}</td>
          <td><span dir="auto">{where(t, g)}</span></td>
          <td><Pill tone={tone(g.severity)} label={t(`severity.${g.severity}`)} /></td>
          <td className={`numeric ${styles.numEnd}`}>{formatNumber(g.times, language)}</td>
          <td className="numeric">{when(g.last_at, language, t)}</td>
        </tr>
      ))}
    </Table>
  );
}

export function ErrList({ t, language, s, rtl }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} error={s.loadError} onRetry={s.retry} touch />;
  if (!s.loading && s.groups.length === 0) return <Empty icon={Bug} text={t("empty")} />;
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.count}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <Rows>
        {s.loading && <Placeholders n={4} />}
        {s.groups.map((g, i) => (
          <Row key={g.id} index={i} rtl={rtl} help="err-row" onOpen={() => s.open(g)} title={<span dir="ltr">{g.error_code}</span>}
            sub={<><span dir="auto">{where(t, g)}</span> · {when(g.last_at, language, t)} · {t("times_short", { n: formatNumber(g.times, language) })}</>}
            end={<Pill tone={tone(g.severity)} label={t(`severity.${g.severity}`)} />} />
        ))}
      </Rows>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

/** Under the table: how many groups are loaded of how many, and how many are critical. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return (
    <div className={styles.legend}><span>{t("legend", { n: loadedOf(t, language, s.paging) })}</span>
      {s.critical !== null && <span className={s.critical ? styles.bad : undefined}>{t("legend.critical", { n: formatNumber(s.critical, language) })}</span>}</div>
  );
}

/** The group picked: its last 20 rows, newest first, each with what the program said. */
export function GroupWindow({ t, language, s, touch }: Omit<P, "rtl">) {
  const g = s.picked;
  return (
    <Modal open={!!g} onClose={s.close} title={g?.error_code ?? t("title")} icon={Bug} context={g ? where(t, g) : t("title")} closeLabel={t("close")} wide help={null}>
      {s.detailError ? <Failed t={t} error={s.detailError} onRetry={s.detailRetry} touch={touch} />
        : !s.detail ? <Placeholders n={5} /> : (
        <Section title={t("rows.title")}>
          {s.detail.length === 0 ? <Empty text={t("rows.none")} /> : s.detail.map((r) => (
            <div key={r.id} className={styles.errRow}>
              <span className={styles.errHead}><b>{when(r.created_at, language, t)}</b>
                <span className={styles.sub}>{t(`severity.${r.severity}`)} · <span dir="ltr">{r.origin}</span>
                  {r.table_name && <> · <span dir="ltr">{r.table_name}{r.row_id !== null ? ` #${r.row_id}` : ""}</span></>}</span></span>
              <span className={styles.message} dir="auto">{r.message ?? t("rows.no_message")}</span>
              {r.details && <pre className={styles.details} dir="ltr">{JSON.stringify(r.details, null, 2)}</pre>}
            </div>
          ))}
        </Section>
      )}
    </Modal>
  );
}
