// apps/staff/app/(shared)/suppliers/suppliers.sections.tsx — the Suppliers page's parts, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27); each view arranges them: the search by name or email and + Supplier
// in the top bar; the suppliers as the shared Table (large screen: Supplier, Email, Invoices, You owe; 50 at a time, sorted
// by the heading tapped) or a list (tablet, phone); "4 of 4 suppliers · You owe: X" under it. A tap opens the supplier's
// own page (supplier/), where their invoices are (owner, 2026-12-14). Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { ChevronLeft, ChevronRight, Plus, Search, Truck, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { SearchField as SharedSearch } from "@fasolya/ui/components/SearchField";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatMoney, formatNumber, isolate, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import type { SuppliersState } from "./suppliers.logic.ts";
import styles from "./suppliers.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { useTapKey } from "@fasolya/ui/allowed";

export type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: SuppliersState; touch: boolean };
export const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, language) : formatNumber(n, language));

function Failed({ t, text, retry, touch }: { t: T; text: string; retry: () => void; touch: boolean }) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(text)}</p>
    {retryHelps(text) && <Button touch={touch} data-help="obvious" onClick={retry}>{t("retry")}</Button>}</div>;
}

/** + Supplier: small, at the end of the top bar (the phone: in its action bar). */
export function AddSupplier({ t, s, touch = false }: Pick<P, "t" | "s"> & { touch?: boolean }) {
  return <Button variant="primary" touch={touch} className={touch ? undefined : styles.small} data-help="supplier-add"
    onClick={(e) => s.openAdd(e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} size={touch ? 18 : 14} />{t("add_supplier")}</Button>;
}

/** The search by name or email: Apple's grey field (in the top bar; above the list on the phone). */
export function SearchField({ t, s, wide = false }: Pick<P, "t" | "s"> & { wide?: boolean }) {
  return <SharedSearch label={t("search")} value={s.search} onChange={s.setSearch} width={190} wide={wide} />;
}

/** The columns; Invoices and You owe sort only for a login with a supplier money permission (FINANCE READ RULE). */
const columns = (t: T, s: SuppliersState): Column[] => [{ id: "name", label: t("col.supplier"), sortable: true },
  { id: "email", label: t("col.email"), sortable: true }, { id: "invoices", label: t("col.invoices"), end: true, sortable: s.moneySeen },
  { id: "due", label: t("col.due"), end: true, sortable: s.moneySeen }];
/** No supplier yet ("Tap Add supplier" only for a login that may press it: useTapKey), or none matches the search. */
function Empty({ t, s }: { t: T; s: SuppliersState }) {
  const none = useTapKey("empty.all", "supplier-add");
  return <div className={styles.empty}><Icon icon={s.searching ? Search : Truck} /><p>{t(s.searching ? "empty.search" : none)}</p></div>;
}

/** The large screen: the suppliers in the shared Table, as designed; a row opens the supplier's page. */
export function SupplierTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} text={s.loadError} retry={s.retry} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t, s)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.loading && s.shown.length === 0 && <Empty t={t} s={s} />}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={4}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.shown.map((x) => (
        <tr key={x.id} className={x.isActive ? "" : styles.off} data-help="supplier" tabIndex={0}
          onClick={() => s.pick(x.id)} onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(x.id); } }}>
          <td><b className={styles.cellName}>{isolate(x.name)}</b></td>
          <td className={styles.subCell}>{x.email ? <bdi dir="ltr">{x.email}</bdi> : "—"}</td>
          <td className={`numeric ${styles.r}`}>{x.invoices === null ? "—" : formatNumber(x.invoices, language)}</td>
          <td className={`numeric ${styles.r}`}>{!s.moneySeen || x.due <= 0 ? "—" : money(x.due, s.base, language)}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same suppliers as one rounded list, its sort and "50 of 80" above it. */
export function SupplierList({ t, language, s, rtl }: Omit<P, "touch"> & { rtl: boolean }) {
  if (s.loadError) return <Failed t={t} text={s.loadError} retry={s.retry} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  if (!s.loading && s.shown.length === 0) return <Empty t={t} s={s} />;   // nothing to show: the message alone, centred in the page's part (STRICT SCREEN RULES 23)
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t, s)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.loading && [0, 1, 2].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.shown.map((x, i) => (
            <ListRow key={x.id} index={i}>
              <button type="button" className={`${styles.insetRow} ${x.isActive ? "" : styles.off}`} data-help="supplier" onClick={() => s.pick(x.id)}>
                <span className={styles.rowText}><span className={styles.cellName}>{isolate(x.name)}</span>
                  <span className={styles.subCell}>{x.email ? <bdi dir="ltr">{x.email}</bdi> : t("no_email")}</span></span>
                <span className={`numeric ${styles.amount}`}>{!s.moneySeen || x.due <= 0 ? "—" : money(x.due, s.base, language)}</span>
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

/** Under the table: how many are loaded of how many, and what is owed to all of them (for a money permission). */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return (
    <div className={styles.legend}><span>{t("legend", { n: loadedOf(t, language, s.paging) })}</span>
      {s.due !== null && <span className={`numeric ${styles.legendEnd}`}>{t("you_owe_all", { amount: money(s.due, s.base, language) })}</span>}</div>
  );
}
