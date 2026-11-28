// shared/ui/components/Table.tsx — the one table of every app (CLAUDE.md STRICT SCREEN RULES 18, ui-instructions.txt
// section 3): each heading lines up with its values (numbers at the end); a sortable heading is a button that sorts the
// whole table by its column, tapped again the other way, with an up or down arrow on the sorted one from the first
// load; the rows load 50 at a time as the person scrolls (the database sorts and pages them, sql/RULES.md: TABLE READ
// RULE), and the end of the table says "Loading more…" or that everything is loaded. PageEnd is the same end for a
// list of cards (the phone and tablet views of a table), and SortPicker the same sort for such a list, which has no headings. The page gives its words through t(); the shared ones are in
// shared/ui/i18n. tableHelp (shared/ui/help.ts) explains the headings once.
import { useEffect, useRef, type ReactNode } from "react";
import { ArrowDown, ArrowUp, ArrowUpDown, ChevronDown } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { formatNumber, type Language } from "../i18n.ts";
import { tableHelp } from "../help.ts";
import styles from "./Table.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type Column = { id: string; label: string; end?: boolean; sortable?: boolean };
export type Sort = { by: string; descending: boolean };
/** What the logic hook knows about the pages loaded so far. */
export type Paging = { loaded: number; total: number; loadingMore: boolean; onMore: () => void;
  failed: string | null };   // the translated reason the last 50 did not come: shown with Try again, never retried by itself

/** The next sort when a heading is tapped: the same column turns around; a new one starts ascending. */
export const nextSort = (s: Sort, by: string): Sort => (s.by === by ? { by, descending: !s.descending } : { by, descending: false });

/** "Loading more…" while a page comes, "All 312 loaded" at the end; it asks for the next 50 when it scrolls into view.
 *  When they fail it says why with Try again, and asks nothing more by itself (a lost network would otherwise ask forever). */
export function PageEnd({ t, language, paging }: { t: T; language: Language; paging: Paging }) {
  const end = useRef<HTMLDivElement>(null);
  const more = paging.loaded < paging.total;
  const { onMore, loadingMore, failed } = paging;
  useEffect(() => {
    const el = end.current;
    if (!el || !more || loadingMore || failed) return;
    // the next 50 start loading a screen before the end, so scrolling never waits at the last row
    const watch = new IntersectionObserver((seen) => { if (seen.some((x) => x.isIntersecting)) onMore(); }, { rootMargin: "400px 0px" });
    watch.observe(el);
    return () => watch.disconnect();
  }, [more, loadingMore, failed, onMore]);
  if (paging.total === 0) return null;
  return (
    <div ref={end} className={styles.end} role="status">
      {failed ? <>{failed} <button type="button" className={styles.retry} data-help={tableHelp.id} onClick={onMore}>{t("table.retry")}</button></>
        : more ? t("table.more") : t("table.all", { n: formatNumber(paging.total, language) })}
    </div>
  );
}

/** "50 of 312": how many are loaded of how many match, for the page's footer. */
export const loadedOf = (t: T, language: Language, paging: Pick<Paging, "loaded" | "total">) =>
  t("table.loaded", { n: formatNumber(paging.loaded, language), total: formatNumber(paging.total, language) });

export function Table({ t, language, columns, sort, onSort, paging, children, empty }: {
  t: T; language: Language; columns: Column[]; sort: Sort; onSort: (next: Sort) => void; paging: Paging;
  children: ReactNode; empty?: ReactNode;
}) {
  // a new order starts at its first row
  const wrap = useRef<HTMLDivElement>(null);
  useEffect(() => { wrap.current?.scrollTo({ top: 0 }); }, [sort.by, sort.descending]);
  return (
    <div ref={wrap} className={styles.wrap}>
      <table className={styles.table}>
        <thead><tr>
          {columns.map((c) => {
            const on = sort.by === c.id;
            const cls = [styles.th, c.end && styles.end_].filter(Boolean).join(" ");
            if (!c.sortable) return <th key={c.id} className={cls}>{c.label}</th>;
            return (
              <th key={c.id} className={cls} aria-sort={on ? (sort.descending ? "descending" : "ascending") : "none"}>
                <button type="button" className={`${styles.sort} ${on ? styles.on : ""}`} data-help={tableHelp.id}
                  title={t("table.sort_by", { column: c.label })} onClick={() => onSort(nextSort(sort, c.id))}>
                  {c.label}
                  <span className={styles.arrow} aria-hidden><Icon icon={on && sort.descending ? ArrowDown : ArrowUp} size={12} /></span>
                </button>
              </th>
            );
          })}
        </tr></thead>
        <tbody>{children}</tbody>
      </table>
      {empty}
      <PageEnd t={t} language={language} paging={paging} />
    </div>
  );
}

/** The sort of a list of cards (a table on the phone and tablet, which has no headings to tap): the column, and the
 *  arrow that turns the order around, as a heading's arrow does. */
/** A choice as a small grey chip with its chevron ("Everyone ▾"), as the studio draws a filter in the top bar: the chosen
 *  word only, as wide as it. Built here beside the sort picker, which looks the same. */
export function ChipSelect({ label, value, options, onChange, "data-help": help }: { label: string; value: string; options: { value: string; label: string }[];
  onChange: (value: string) => void; "data-help": string }) {
  return (
    <label className={styles.pick}>
      <select className={styles.select} aria-label={label} data-help={help} value={value} onChange={(e) => onChange(e.target.value)}>
        {options.map((o) => <option key={o.value} value={o.value}>{o.label}</option>)}
      </select><Icon icon={ChevronDown} size={13} /></label>
  );
}

export function SortPicker({ t, columns, sort, onSort }: { t: T; columns: Column[]; sort: Sort; onSort: (next: Sort) => void }) {
  return (
    <span className={styles.picker}>
      <label className={styles.pick}><Icon icon={ArrowUpDown} size={13} />
        <select className={styles.select} aria-label={t("table.sort")} data-help={tableHelp.id} value={sort.by}
          onChange={(e) => onSort({ by: e.target.value, descending: false })}>
          {columns.filter((c) => c.sortable).map((c) => <option key={c.id} value={c.id}>{c.label}</option>)}
        </select></label>
      <button type="button" className={styles.pick} data-help={tableHelp.id} aria-label={t(sort.descending ? "table.descending" : "table.ascending")}
        title={t(sort.descending ? "table.descending" : "table.ascending")} onClick={() => onSort(nextSort(sort, sort.by))}>
        <Icon icon={sort.descending ? ArrowDown : ArrowUp} size={14} /></button>
    </span>
  );
}
