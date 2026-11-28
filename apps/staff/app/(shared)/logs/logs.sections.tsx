// apps/staff/app/(shared)/logs/logs.sections.tsx — the Change history's parts, as designed in parked/apple-design/studio.html
// (owner, 2026-11-27); each view arranges them: Today, 7 days or 30 days and Everyone ▾ in the top bar; the changes as the
// shared Table (large screen: When, Who, What, Which, Change; newest first, 50 at a time, sorted by the heading tapped) or a
// list (tablet, phone); "50 of 312 changes" under it; the change picked in the detail column (each field: was → now). Reads
// only. Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { ArrowLeft, ArrowRight, ChevronLeft, ChevronRight, History, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { ChipSelect, loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatDateTime, formatMoney, formatNumber, isolate, type Language } from "@fasolya/ui/i18n";
import { fieldChange, type LogEntry, type LogPeriod } from "@fasolya/services/logs";
import { MONEY_FIELDS, fieldWords, valueText } from "./logs.period.ts";
import type { LogsState } from "./logs.logic.ts";
import styles from "./logs.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: LogsState; touch: boolean };

/** The records and fields this page has words for; any other shows its own name as words. */
const TABLES = ["reservation", "reservation_order", "reservation_transaction", "reservation_discount", "place", "menu", "product", "product_price",
  "product_prep", "product_finish", "product_finish_movement", "supplier", "invoice", "invoice_transaction", "invoice_discount", "expenditure",
  "expenditure_type", "add_take_money", "business_customer", "staff", "access_permission", "currency", "exchange_rate", "business", "booking",
  "business_summary", "order_status", "customer_order_tracking", "product_img", "shortcut_order", "menu_printer", "business_sync",
  "business_email_change"];
const FIELDS = ["amount", "price", "total", "total_cost", "quantity", "note", "type", "method", "name", "username", "is_active", "is_deleted", "status",
  "permission", "rate", "code", "balance", "id_currency", "id_product", "id_invoice", "reason"];
/** Internal row numbers, whole rows and file paths are left out of a change's detail (the currency is shown by its code). */
const HIDDEN_FIELD = (k: string) => k === "old_value" || k === "new_value" || k === "reversed_by" || k === "cloud_path" || k === "local_path"
  || (k.startsWith("id_") && k !== "id_currency");
/** Words the database saves (payment, damaged, cash…) shown in the person's language. */
const VALUES = ["payment", "debt", "debt_payment", "write_off", "debt_write_off", "refund", "tip", "damaged", "consumed", "returned_to_supplier", "sold",
  "purchase", "production", "cash", "card", "transfer", "percent", "on_site", "takeaway", "delivery", "available", "not_available"];
// shortcut: times in the device's time zone (the session does not carry the business's yet); upgrade when it does
const when = (d: Date, language: Language) => formatDateTime(d, language, Intl.DateTimeFormat().resolvedOptions().timeZone,
  { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });

const tableName = (t: T, table: string) => (TABLES.includes(table) ? t(`table.${table}`) : fieldWords(table));
const who = (t: T, e: LogEntry) => (e.who.id === null ? t("system") : e.who.name || t("owner"));
/** "Added a payment", "Changed a product price". */
const sentence = (t: T, e: LogEntry) => t(`action.${e.action}`, { what: tableName(t, e.table) });
const fieldName = (t: T, k: string) => (FIELDS.includes(k) ? t(`field.${k}`) : fieldWords(k));

/** A change's fields a person reads: a whole old row (old_value: {…}) and internal row numbers are left out; the currency
 *  shows by its code. */
function fieldsOf(s: LogsState, e: LogEntry): [string, unknown][] {
  return Object.entries(e.details).filter(([k, v]) => !HIDDEN_FIELD(k) && !(k === "type" && typeof v === "number"))
    .map(([k, v]): [string, unknown] => (k === "id_currency" ? [k, s.currencies.find((c) => c.id === Number(v))?.code ?? v] : [k, v]));
}
/** One value as words: money with its currency, a saved word in the person's language, yes or no. */
function shown(t: T, language: Language, s: LogsState, e: LogEntry, field: string, v: unknown) {
  const cur = s.currencies.find((c) => c.id === Number(e.details.id_currency)) ?? s.base;
  return MONEY_FIELDS.has(field) && typeof v === "number" && cur ? formatMoney(v, cur.code, cur.decimals, language)
    : typeof v === "string" && VALUES.includes(v) ? t(`value.${v}`) : valueText(v, t("yes"), t("no"), "—");
}
/** The Change column: the first field with a value, "14,000 → 15,000 IQD" when it changed, else "Price: 15,000 IQD". */
function summary(t: T, language: Language, s: LogsState, e: LogEntry) {
  const fields = fieldsOf(s, e);
  const f = fields.find(([, v]) => v !== null && v !== "") ?? fields[0];
  if (!f) return "—";
  const c = fieldChange(f[1]);
  return c.changed ? `${shown(t, language, s, e, f[0], c.old)} → ${shown(t, language, s, e, f[0], c.now)}` : `${fieldName(t, f[0])}: ${shown(t, language, s, e, f[0], c.now)}`;
}
const which = (language: Language, e: LogEntry) => (e.recordId === null ? "—" : `#${formatNumber(e.recordId, language)}`);

/** Today, 7 days or 30 days, as Apple's segmented switch. */
export function PeriodStrip({ t, s }: Pick<P, "t" | "s">) {
  const tiles = (["today", "7_days", "30_days"] as const).map((p) => ({ id: p, label: t(`period.${p}`) }));
  return <TileStrip label={t("period.label")} data-help="log-period" tiles={tiles} selected={s.period} onPick={(id) => s.setPeriod(id as LogPeriod)} />;
}

/** Everyone ▾: everyone's changes, or one person's. */
export function WhoChip({ t, s }: Pick<P, "t" | "s">) {
  return <ChipSelect label={t("filter.who")} data-help="log-who" value={s.who === null ? "" : String(s.who)} onChange={(v) => s.setWho(v === "" ? null : Number(v))}
    options={[{ value: "", label: t("filter.everyone") }, ...s.people.map((p) => ({ value: String(p.id), label: p.name || t("owner") }))]} />;
}

const columns = (t: T): Column[] => [{ id: "when", label: t("col.when"), sortable: true }, { id: "who", label: t("col.who"), sortable: true },
  { id: "what", label: t("col.what"), sortable: true }, { id: "which", label: t("col.which"), sortable: true }, { id: "change", label: t("col.change") }];
const empty = (t: T) => <div className={styles.empty}><Icon icon={History} /><p>{t("empty")}</p></div>;
function Failed({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError ?? "error.UNKNOWN")}</p>
    <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>;
}

/** The large screen: the changes in the shared Table, as designed. */
export function LogTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} s={s} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.loading && s.rows.length === 0 && empty(t)}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={5}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.rows.map((e) => (
        <tr key={e.id} data-help="log-row" aria-selected={s.current?.id === e.id} tabIndex={0} onClick={() => s.pick(e.id)}
          onKeyDown={(ev) => { if (ev.key === "Enter" || ev.key === " ") { ev.preventDefault(); s.pick(e.id); } }}>
          <td className={`numeric ${styles.subCell}`}>{when(e.at, language)}</td>
          <td><b className={styles.cellName} dir="auto">{who(t, e)}</b></td>
          <td>{sentence(t, e)}</td>
          <td className="numeric">{which(language, e)}</td>
          <td className={styles.change}>{isolate(summary(t, language, s, e))}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same changes as one rounded list, its sort and "50 of 312" above it. */
export function LogList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Failed t={t} s={s} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.loading && [0, 1, 2].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        {!s.loading && s.rows.length === 0 && empty(t)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.rows.map((e, i) => (
            <ListRow key={e.id} index={Math.min(i, 12)}>
              <button type="button" className={`${styles.insetRow} ${chosen && s.current?.id === e.id ? styles.sel : ""}`} data-help="log-row"
                aria-pressed={chosen ? s.current?.id === e.id : undefined} onClick={() => s.pick(e.id)}>
                <span className={styles.rowText}><span>{sentence(t, e)} <span className="numeric">{which(language, e)}</span></span>
                  <span className={styles.subCell}><span dir="auto">{who(t, e)}</span> · {when(e.at, language)}</span></span>
                <span className={styles.chev}><Icon icon={Next} size={16} /></span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

/** Under the table: how many are loaded of how many. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}><span>{t("legend", { n: loadedOf(t, language, s.paging) })}</span></div>;
}

/** The change picked, in the detail column (on the phone, its own screen with Back): when and who, what it was, and each
 *  field (was → now). */
export function LogDetail({ t, language, s, back }: Omit<P, "touch"> & { back?: { rtl: boolean } }) {
  const e = s.current;
  if (!e) return <aside className={styles.detail}>{!s.loading && <div className={styles.empty}><Icon icon={History} /><p>{t("pick")}</p></div>}</aside>;
  const fields = fieldsOf(s, e);
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <button type="button" className={styles.back} data-help="back" onClick={() => s.pick(null)}>
          <Icon icon={back.rtl ? ArrowRight : ArrowLeft} size={16} />{t("title")}</button>}
        <span className={styles.headSub}>{when(e.at, language)} · <span dir="auto">{who(t, e)}</span></span>
        <b className={styles.headTitle}>{sentence(t, e)} <span className="numeric">{which(language, e)}</span></b>
      </div>
      <div className={styles.lines}>
        <div className={styles.sec}>{t(`kind.${e.action}`)}</div>
        {fields.length === 0 && <div className={styles.line}><span className={styles.subCell}>{t("no_details")}</span></div>}
        {fields.map(([k, v]) => {
          const c = fieldChange(v);
          return (
            <div key={k} className={styles.line}>
              <span className={styles.key}>{fieldName(t, k)}</span>
              <span className={styles.value}>{c.changed
                ? <><span className={styles.old}>{shown(t, language, s, e, k, c.old)}</span> → <b>{shown(t, language, s, e, k, c.now)}</b></>
                : <b>{shown(t, language, s, e, k, c.now)}</b>}</span>
            </div>
          );
        })}
      </div>
    </aside>
  );
}
