// apps/staff/app/(shared)/logs/logs.sections.tsx — the Activity log's parts, the same in every layout: the period tiles on
// the header band, the filters (who, what), the changes newest first ("sara · Added a payment", when), Load older, and
// one change in detail (each field: was → now). Reads only. Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { Bot, ChevronsDown, History, Minus, PencilLine, Plus, TriangleAlert, UserRound } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Select } from "@fasolya/ui/components/Select";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatDateTime, formatMoney, type Language } from "@fasolya/ui/i18n";
import { fieldChange, type LogEntry } from "@fasolya/services/logs";
import { MONEY_FIELDS, fieldWords, valueText } from "./logs.period.ts";
import type { LogsState } from "./logs.logic.ts";
import styles from "./logs.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: LogsState; touch: boolean };

/** The records and fields this page has words for; any other shows its own name as words. */
const TABLES = ["reservation", "reservation_order", "reservation_transaction", "reservation_discount", "place", "menu", "product", "product_price",
  "product_prep", "product_finish", "product_finish_movement", "supplier", "invoice", "invoice_transaction", "invoice_discount", "expenditure",
  "expenditure_type", "add_take_money", "business_customer", "staff", "access_permission", "currency", "exchange_rate", "business", "booking",
  "business_summary", "order_status", "customer_order_tracking"];
const FIELDS = ["amount", "price", "total", "total_cost", "quantity", "note", "type", "method", "name", "username", "is_active", "is_deleted", "status",
  "permission", "rate", "code", "balance", "id_currency", "id_product", "id_invoice", "reason"];
/** Internal row numbers and whole rows are left out of a change's detail (the currency is shown by its code). */
const HIDDEN_FIELD = (k: string) => k === "old_value" || k === "new_value" || k === "reversed_by" || (k.startsWith("id_") && k !== "id_currency");
/** Words the database saves (payment, damaged, cash…) shown in the person's language. */
const VALUES = ["payment", "debt", "debt_payment", "write_off", "debt_write_off", "refund", "tip", "damaged", "consumed", "returned_to_supplier", "sold",
  "purchase", "production", "cash", "card", "transfer", "percent", "on_site", "takeaway", "delivery", "available", "not_available"];
const ICON = { insert: Plus, update: PencilLine, delete: Minus };
// shortcut: times in the device's time zone (the session does not carry the business's yet); upgrade when it does
const when = (d: Date, language: Language) => formatDateTime(d, language, Intl.DateTimeFormat().resolvedOptions().timeZone, { dateStyle: "medium", timeStyle: "short" });

export const tableName = (t: T, table: string) => (TABLES.includes(table) ? t(`table.${table}`) : fieldWords(table));
const who = (t: T, e: LogEntry) => (e.who.id === null ? t("system") : e.who.name || t("owner"));
/** "Added a payment", "Changed a product price". */
export const sentence = (t: T, e: LogEntry) => t(`action.${e.action}`, { what: tableName(t, e.table) });

export function PeriodStrip({ t, s }: Pick<P, "t" | "s">) {
  const tiles = (["today", "week", "month", "all"] as const).map((p) => ({ id: p, label: t(`period.${p}`) }));
  return <TileStrip label={t("period.label")} data-help="log-period" tiles={tiles} selected={s.period} onPick={(id) => s.setPeriod(id as typeof s.period)} />;
}

/** Who and what, over the list. */
export function Filters({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <div className={styles.filters}>
      <Select label={t("filter.who")} touch={touch} value={s.who === null ? "" : String(s.who)}
        options={[{ value: "", label: t("filter.everyone") }, ...s.people.map((p) => ({ value: String(p.id), label: p.name || t("owner") })),
          { value: "system", label: t("system") }]}
        onChange={(e) => s.setWho(e.target.value === "" ? null : e.target.value === "system" ? "system" : Number(e.target.value))} />
      <Select label={t("filter.what")} touch={touch} value={s.table ?? ""}
        options={[{ value: "", label: t("filter.everything") }, ...[...new Set([...s.tables, ...(s.table ? [s.table] : [])])].map((x) => ({ value: x, label: tableName(t, x) }))]}
        onChange={(e) => s.setTable(e.target.value || null)} />
    </div>
  );
}

export function LogList({ t, language, s, touch }: P) {
  if (s.loadError) return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
    <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>;
  if (s.loading) return <div className={styles.list}>{[0, 1, 2, 3, 4].map((i) => <Skeleton key={i} height={60} radius={16} />)}</div>;
  if (!s.rows!.length) return <div className={styles.empty}><Icon icon={History} /><p>{t("empty")}</p></div>;
  return (
    <div className={styles.list}>
      <AnimatePresence mode="popLayout" initial={false}>
        {s.rows!.map((e, i) => (
          <ListRow key={e.id} index={Math.min(i, 12)}>
            <button type="button" className={`${styles.row} ${s.picked === e.id ? styles.rowOn : ""}`} data-help="log-row" aria-pressed={s.picked === e.id}
              onClick={() => s.pick(e.id)}>
              <span className={`${styles.icon} ${styles[e.action]}`}><Icon icon={ICON[e.action]} size={16} /></span>
              <span className={styles.text}>
                <span className={styles.what}>{sentence(t, e)}</span>
                <span className={styles.meta}><Icon icon={e.who.id === null ? Bot : UserRound} size={13} /><span dir="auto">{who(t, e)}</span> · {when(e.at, language)}</span>
              </span>
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
      {s.more && <Button touch={touch} data-help="log-more" loading={s.loadingMore} onClick={() => void s.loadOlder()}><Icon icon={ChevronsDown} />{t("older")}</Button>}
    </div>
  );
}

/** One change: who, when, and each field (was → now). */
export function LogDetail({ t, language, s }: Omit<P, "touch">) {
  const e = s.current;
  if (!e) return <div className={styles.empty}><Icon icon={History} /><p>{t("pick")}</p></div>;
  const cur = s.currencies.find((c) => c.id === Number(e.details.id_currency)) ?? s.base;
  const show = (field: string, v: unknown) => (MONEY_FIELDS.has(field) && typeof v === "number" && cur
    ? formatMoney(v, cur.code, cur.decimals, language) : typeof v === "string" && VALUES.includes(v) ? t(`value.${v}`) : valueText(v, t("yes"), t("no"), "—"));
  // a whole old row (old_value: {…}) repeats every column, and an internal row number ("id_invoice: 163") means nothing to
  // a person: only the fields named on their own are shown, the currency by its code
  const fields = Object.entries(e.details).filter(([k, v]) => !HIDDEN_FIELD(k) && !(k === "type" && typeof v === "number"))
    .map(([k, v]): [string, unknown] => (k === "id_currency" ? [k, s.currencies.find((c) => c.id === Number(v))?.code ?? v] : [k, v]));
  return (
    <div className={styles.detail}>
      <div className={styles.head}>
        <span className={`${styles.icon} ${styles[e.action]}`}><Icon icon={ICON[e.action]} size={18} /></span>
        <span className={styles.text}>
          <span className={styles.big}>{sentence(t, e)}</span>
          <span className={styles.meta}><span dir="auto">{who(t, e)}</span> · {when(e.at, language)}</span>
        </span>
      </div>
      {fields.length === 0 && <p className={styles.hint}>{t("no_details")}</p>}
      <dl className={styles.fields}>
        {fields.map(([k, v]) => {
          const c = fieldChange(v);
          return (
            <div key={k} className={styles.field}>
              <dt>{FIELDS.includes(k) ? t(`field.${k}`) : fieldWords(k)}</dt>
              <dd>{c.changed ? <><span className={styles.old}>{show(k, c.old)}</span> → <strong>{show(k, c.now)}</strong></> : <strong>{show(k, c.now)}</strong>}</dd>
            </div>
          );
        })}
      </dl>
    </div>
  );
}
