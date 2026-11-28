// apps/staff/app/(shared)/printers/printers.sections.tsx — the Printers page's parts, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27): the printers as the shared Table (Printer, Connected, Prints, and
// "Not found"; sorted by the heading tapped, 50 at a time), on the tablet and phone a list; "2 of 2 printers" under it with
// the sections no printer prints, in red; the printer picked in the detail column (a switch per menu section, saved at
// once; Forget it for one the shop computer no longer finds); and the forget window. Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { ArrowLeft, ArrowRight, ChevronLeft, ChevronRight, Printer, TriangleAlert, Trash2 } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { isolate, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import { errorKey, type PrinterRow, type PrintersState } from "./printers.logic.ts";
import styles from "./printers.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: PrintersState; touch: boolean };

const connection = (t: T, r: PrinterRow) => (r.connection ? t(`connection.${r.connection}`) : "—");
const prints = (language: Language, r: PrinterRow) => r.sections.map((x) => pickText(x.name, language)).join(", ");
const columns = (t: T): Column[] => [{ id: "name", label: t("col.printer"), sortable: true }, { id: "connection", label: t("col.connected") },
  { id: "sections", label: t("col.prints"), sortable: true }, { id: "state", label: "" }];
const notFound = (t: T, r: PrinterRow) => (r.found === false ? <span className={styles.badgeOff}>{t("not_found")}</span> : null);
function Failed({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError ?? "error.UNKNOWN")}</p>
    <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>;
}
const empty = (t: T) => <div className={styles.empty}><Icon icon={Printer} /><p>{t("empty")}</p></div>;

/** The large screen: the printers in the shared Table, as designed. */
export function PrinterTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} s={s} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!s.loading && s.rows.length === 0 && empty(t)}>
      {s.loading && [0, 1].map((i) => <tr key={i}><td colSpan={4}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.rows.map((r) => (
        <tr key={r.name} className={r.found === false ? styles.faded : ""} data-help="printer" aria-selected={s.current?.name === r.name} tabIndex={0}
          onClick={() => s.pick(r.name)} onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(r.name); } }}>
          <td><b className={styles.cellName}>{isolate(r.name)}</b></td>
          <td>{connection(t, r)}</td>
          <td>{r.sections.length ? prints(language, r) : <span className={styles.subCell}>{t("nothing")}</span>}</td>
          <td className={styles.r}>{notFound(t, r)}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same printers as one rounded list, its sort and "2 of 2" above it. */
export function PrinterList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Failed t={t} s={s} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.loading && [0, 1].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        {!s.loading && s.rows.length === 0 && empty(t)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.rows.map((r, i) => (
            <ListRow key={r.name} index={i}>
              <button type="button" className={`${styles.insetRow} ${chosen && s.current?.name === r.name ? styles.sel : ""} ${r.found === false ? styles.faded : ""}`}
                data-help="printer" aria-pressed={chosen ? s.current?.name === r.name : undefined} onClick={() => s.pick(r.name)}>
                <span className={styles.rowText}><b className={styles.cellName}>{isolate(r.name)}</b>
                  <span className={styles.subCell}>{[r.connection ? connection(t, r) : "", r.sections.length ? prints(language, r) : t("nothing")].filter(Boolean).join(" · ")}</span></span>
                {notFound(t, r)}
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

/** Under the table: how many are loaded of how many, and the sections no printer prints (their tickets print nowhere). */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return (
    <div className={styles.legend}>
      <span>{t(s.shopComputer ? "legend_found" : "legend", { n: loadedOf(t, language, s.paging) })}</span>
      {s.unprinted.length > 0 && <span className={styles.legendWarn}>{t("unprinted", { sections: s.unprinted.map((x) => pickText(x.name, language)).join(", ") })}</span>}
    </div>
  );
}

/** The printer picked, in the detail column (on the phone, its own screen with Back): how it is connected and whether the
 *  shop computer finds it; a switch per menu section, saved at once; Forget it when the shop computer no longer finds it. */
export function PrinterDetail({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const c = s.current;
  if (!c) return <aside className={styles.detail}>{!s.loading && <div className={styles.empty}><Icon icon={Printer} /><p>{t(s.shopComputer ? "pick" : "pick_cloud")}</p></div>}</aside>;
  const head = [c.connection ? t(`kind.${c.connection}`) : t("kind.unknown"), c.found === null ? "" : t(c.found ? "found" : "not_found_now")].filter(Boolean).join(" · ");
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <button type="button" className={styles.back} data-help="back" onClick={() => s.pick(null)}>
          <Icon icon={back.rtl ? ArrowRight : ArrowLeft} size={16} />{t("title")}</button>}
        <span className={styles.headSub}>{head}</span>
        <b className={styles.headTitle}>{isolate(c.name)}</b>
      </div>
      <div className={styles.lines}>
        {c.found === false && <div className={styles.line}><span className={styles.warnText}>{t("lost")}</span></div>}
        {c.found === null && <div className={styles.line}><span className={styles.subCell}>{t("cloud_hint")}</span></div>}
        <div className={styles.sec}>{t("prints_sections")}</div>
        {s.sections.map((x) => {
          const name = pickText(x.name, language);
          return (
            <div key={x.id} className={styles.line}>
              <Switch on={c.sections.some((y) => y.idMenu === x.id)} label={name} touch={touch} data-help="section" disabled={s.saving}
                onChange={(on) => void s.toggle(c, x, name, on)} className={styles.switchRow} />
            </div>
          );
        })}
      </div>
      {c.found === false && (
        <div className={styles.acts}>
          <Button variant="danger" touch={touch} data-help="forget" onClick={(e) => s.askForget(c.name, e.currentTarget.getBoundingClientRect())}>{t("forget")}</Button>
        </div>
      )}
    </aside>
  );
}

/** Forgetting a printer the shop computer no longer finds: its sections stop printing on it. */
export function ForgetWindow({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const w = s.forgetting;
  return (
    <Modal open={!!w} onClose={s.closeForget} tone="danger" title={w ? t("forget_title", { printer: w.name }) : ""} icon={Trash2} context={t("title")}
      closeLabel={t("close")} origin={w?.from}
      footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="forget-confirm" onClick={() => void s.forget()}>{t("forget")}</Button>}>
      <div className={styles.form}>
        <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("forget_warning")}</p>
        <Reveal show={!!s.problem} gap={12}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.problem ? t(errorKey(s.problem)) : ""}</p></Reveal>
      </div>
    </Modal>
  );
}
