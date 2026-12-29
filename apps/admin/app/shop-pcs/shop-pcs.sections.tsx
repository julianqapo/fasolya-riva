// apps/admin/app/shop-pcs/shop-pcs.sections.tsx — the Shop PCs page's parts; each view arranges them: All, Problem or Waiting
// (with their counts) and the search in the top bar; every shop PC as the shared Table (large screen) or one list (tablet,
// phone): its business, the version it runs, when it last reached the cloud, its changes not sent yet, its errors in 24
// hours, and how it is doing. Reads only. Props in, callbacks out; no data access.
import { MonitorCog } from "lucide-react";
import { SearchField } from "@fasolya/ui/components/SearchField";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import type { Tone } from "@fasolya/ui/components/StatusPill";
import { formatNumber, type Language } from "@fasolya/ui/i18n";
import type { ShopPcRow, ShopPcShow } from "@fasolya/services/admin";
import { Empty, Failed, Pill, Placeholders, Row, Rows } from "../parts.tsx";
import { when } from "../format.ts";
import type { ShopPcsState } from "./shop-pcs.logic.ts";
import styles from "./shop-pcs.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: ShopPcsState; rtl: boolean };

/** All, Problem, Waiting (with their counts), then the search. */
export function Tools({ t, language, s, wide = false }: Pick<P, "t" | "language" | "s"> & { wide?: boolean }) {
  const n = (x: number | null) => (x === null ? undefined : formatNumber(x, language));
  const tiles = [{ id: "all", label: t("show.all") }, { id: "problem", label: t("show.problem"), count: n(s.problems) },
    { id: "waiting", label: t("show.waiting"), count: n(s.waiting) }];
  return (
    <span className={styles.tools}>
      <TileStrip label={t("show.label")} data-help="pc-show" tiles={tiles} selected={s.show} onPick={(id) => s.setShow(id as ShopPcShow)} />
      <SearchField label={t("search")} value={s.search} onChange={s.setSearch} wide={wide} maxLength={100} />
    </span>
  );
}

/** How the PC is doing, in one word and its colour: a problem red, waiting for approval orange, a cloud business's PC "Not
 *  watched", else fine. Why not watched: only a hybrid business's PC reports to the cloud (fn_shop_pc_health), so a cloud
 *  business's printing PC that is unplugged would still say "Fine". */
function health(t: T, r: ShopPcRow): { tone: Tone; label: string } {
  if (r.sync_problem) return { tone: "danger", label: t(`problem.${r.sync_problem}`) };
  if (r.waiting_since) return { tone: "highlight", label: t("problem.WAITING") };
  if (!r.has_server) return { tone: "highlight", label: t("problem.NO_PC") };
  if (r.sync_type === "cloud") return { tone: "secondary", label: t("problem.CLOUD") };
  return { tone: "secondary", label: t("problem.FINE") };
}

const columns = (t: T): Column[] => [{ id: "name", label: t("col.name"), sortable: true }, { id: "health", label: t("col.health") },
  { id: "server_version", label: t("col.version"), sortable: true }, { id: "pc_seen_at", label: t("col.seen"), sortable: true },
  { id: "unsent", label: t("col.unsent"), sortable: true, end: true }, { id: "errors_24h", label: t("col.errors"), sortable: true, end: true }];

export function PcTable({ t, language, s }: Omit<P, "rtl">) {
  if (s.loadError) return <Failed t={t} error={s.loadError} onRetry={s.retry} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.loading && s.rows.length === 0 && <Empty icon={MonitorCog} text={t("empty")} />}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={6}><Placeholders n={1} /></td></tr>)}
      {s.rows.map((r) => { const h = health(t, r); return (
        <tr key={r.id}>
          <td><b dir="auto">{r.name}</b><span className={styles.sub}>{t(`type.${r.business_type}`)} · {t(`sync.${r.sync_type}`)}</span></td>
          <td><Pill tone={h.tone} label={h.label} /></td>
          <td className="numeric"><span dir="ltr">{r.server_version ?? t("none")}</span></td>
          <td className="numeric">{when(r.pc_seen_at, language, t)}</td>
          <td className={`numeric ${styles.numEnd}`}>{r.unsent === null ? t("none") : formatNumber(r.unsent, language)}</td>
          <td className={`numeric ${styles.numEnd}`}>{formatNumber(r.errors_24h, language)}</td>
        </tr>
      ); })}
    </Table>
  );
}

export function PcList({ t, language, s, rtl }: P) {
  if (s.loadError) return <Failed t={t} error={s.loadError} onRetry={s.retry} touch />;
  if (!s.loading && s.rows.length === 0) return <Empty icon={MonitorCog} text={t("empty")} />;
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.count}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <Rows>
        {s.loading && <Placeholders n={4} />}
        {s.rows.map((r, i) => { const h = health(t, r); return (
          <Row key={r.id} index={i} rtl={rtl} title={<span dir="auto">{r.name}</span>}
            sub={<>{t("seen_short", { when: when(r.pc_seen_at, language, t) })} · <span dir="ltr">{r.server_version ?? t("none")}</span>
              {r.errors_24h > 0 && <> · {t("errors_short", { n: formatNumber(r.errors_24h, language) })}</>}</>}
            end={<Pill tone={h.tone} label={h.label} />} />
        ); })}
      </Rows>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}>{t("legend", { n: loadedOf(t, language, s.paging) })}</div>;
}
