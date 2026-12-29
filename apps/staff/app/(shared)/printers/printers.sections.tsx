// apps/staff/app/(shared)/printers/printers.sections.tsx — the Printers page's parts, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27; naming, paper and Print test: 2026-12-03): the printers as the shared
// Table (Printer, Connected, Prints, and "Not found" or "No name yet"; sorted by the heading tapped, 50 at a time), on the
// tablet and phone a list; under it "2 of 2 printers", Look again, and the sections no printer prints, in red; the printer
// picked in the detail column (Print test, its name and paper, a switch per menu section and one for the bills and
// receipts (BILL PRINT RULE), each saved at once, Forget it for one
// the shop computer no longer finds); the name window and the forget window. Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { ChevronLeft, ChevronRight, Pencil, Printer, TriangleAlert, Trash2 } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { isolate, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import { errorKey, type PrinterRow, type PrintersState } from "./printers.logic.ts";
import styles from "./printers.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { BackLink } from "@fasolya/ui/components/BackLink";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: PrintersState; touch: boolean };

const PAPERS = [80, 58] as const;
/** "Network · EPSON TM-T20III": how it is connected, and its brand and model when the printer says them. */
const connection = (t: T, r: PrinterRow) => [t(`connection.${r.connection}`), r.model ? isolate(r.model) : ""].filter(Boolean).join(" · ");
/** What it prints: its sections, and "Bills" on the bills printer. */
const prints = (t: T, language: Language, r: PrinterRow) => [...r.sections.map((x) => pickText(x.name, language)), ...(r.printsBills ? [t("bills")] : [])].join(", ");
const printsSomething = (r: PrinterRow) => r.sections.length > 0 || r.printsBills;
const columns = (t: T): Column[] => [{ id: "name", label: t("col.printer"), sortable: true }, { id: "connection", label: t("col.connected") },
  { id: "sections", label: t("col.prints"), sortable: true }, { id: "state", label: "" }];
const badge = (t: T, r: PrinterRow) => (r.found === false ? <span className={styles.badgeOff}>{t("not_found")}</span>
  : r.id === null ? <span className={styles.badge}>{t("no_name")}</span> : null);
function Failed({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError ?? "error.UNKNOWN")}</p>
    {retryHelps(s.loadError) && <Button touch={touch} data-help="obvious" onClick={s.retry}>{t("retry")}</Button>}</div>;
}
const empty = (t: T, s: PrintersState) => <div className={styles.empty}><Icon icon={Printer} /><p>{t(s.cloud ? "empty" : "empty_found")}</p></div>;
/** Nothing to show yet: the printers as set, or (a shop with none set) while the shop computer still looks for them. */
const waiting = (s: PrintersState) => s.loading || (s.looking && s.rows.length === 0);

/** The large screen: the printers in the shared Table, as designed. */
export function PrinterTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} s={s} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging}
      empty={!waiting(s) && s.rows.length === 0 && empty(t, s)}>
      {waiting(s) && [0, 1].map((i) => <tr key={i}><td colSpan={4}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.rows.map((r) => (
        <tr key={r.hardwareId} className={r.found === false ? styles.faded : ""} data-help="printer" aria-selected={s.current?.hardwareId === r.hardwareId} tabIndex={0}
          onClick={() => s.pick(r.hardwareId)} onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(r.hardwareId); } }}>
          <td><b className={styles.cellName}>{isolate(r.name)}</b></td>
          <td>{connection(t, r)}</td>
          <td>{printsSomething(r) ? prints(t, language, r) : <span className={styles.subCell}>{t("nothing")}</span>}</td>
          <td className={styles.r}>{badge(t, r)}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same printers as one rounded list, its sort and "2 of 2" above it. */
export function PrinterList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Failed t={t} s={s} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  if (!waiting(s) && s.rows.length === 0) return empty(t, s);   // nothing to show: the message alone, centred in the page's part (STRICT SCREEN RULES 23)
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {waiting(s) && [0, 1].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.rows.map((r, i) => (
            <ListRow key={r.hardwareId} index={i}>
              <button type="button" className={`${styles.insetRow} ${chosen && s.current?.hardwareId === r.hardwareId ? styles.sel : ""} ${r.found === false ? styles.faded : ""}`}
                data-help="printer" aria-pressed={chosen ? s.current?.hardwareId === r.hardwareId : undefined} onClick={() => s.pick(r.hardwareId)}>
                <span className={styles.rowText}><b className={styles.cellName}>{isolate(r.name)}</b>
                  <span className={styles.subCell}>{[connection(t, r), printsSomething(r) ? prints(t, language, r) : t("nothing")].join(" · ")}</span></span>
                {badge(t, r)}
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

/** Under the table: how many are loaded of how many, Look again at the shop (a printer just plugged in), and the sections
 *  no printer prints (their tickets print nowhere). */
export function Legend({ t, language, s, touch }: P) {
  const n = loadedOf(t, language, s.paging);
  return (
    <div className={styles.legend}>
      <span role="status">{s.cloud ? t("legend", { n }) : s.looking ? t("looking") : s.lookFailed ? t(s.lookFailed) : t("legend_found", { n })}</span>
      {!s.cloud && <Button touch={touch} viewOnlyOk data-help="look" disabled={s.looking} onClick={s.look}>{t("look")}</Button>}
      {s.unprinted.length > 0 && <span className={styles.legendWarn}>{t("unprinted", { sections: s.unprinted.map((x) => pickText(x.name, language)).join(", ") })}</span>}
      {/* the business's one switch for every printer (CANCEL TICKET RULE, 0337): shown once the printers are read */}
      {s.rows.some((r) => r.id !== null) && (
        <span className={styles.legendSwitch}>
          <Switch on={s.printCancelled} label={t("cancelled_switch")} touch={touch} data-help="print-cancelled" disabled={s.saving}
            onChange={(on) => s.togglePrintCancelled(on)} />
        </span>
      )}
    </div>
  );
}

/** The printer picked, in the detail column (on the phone, its own screen with Back): how it is connected, its paper and
 *  whether the shop computer finds it; without a name yet, what to do; with one, a switch per menu section, saved at once;
 *  Print test where the shop computer finds it, its name and paper, and Forget it when it is no longer found. */
export function PrinterDetail({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const c = s.current;
  if (!c) return <aside className={styles.detail}>{!waiting(s) && <div className={styles.empty}><Icon icon={Printer} /><p>{t(s.cloud ? "pick_cloud" : "pick")}</p></div>}</aside>;
  const head = [t(`kind.${c.connection}`), c.model ? isolate(c.model) : "", c.id === null ? "" : t("paper_mm", { n: c.paperMm }),
    c.found === null ? "" : t(c.found ? "found" : "not_found_now")].filter(Boolean).join(" · ");
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <BackLink className={styles.back} rtl={back.rtl} label={t("title")} data-help="back" onClick={() => s.pick(null)} />}
        <span className={styles.headSub}>{head}</span>
        <b className={styles.headTitle}>{isolate(c.name)}</b>
      </div>
      <div className={styles.lines}>
        {c.found === false && <div className={styles.line}><span className={styles.warnText}>{t("lost")}</span></div>}
        {s.cloud && <div className={styles.line}><span className={styles.subCell}>{t("cloud_hint")}</span></div>}
        {c.id === null
          ? <ol className={styles.steps}><li>{t("name_step.1")}</li><li>{t("name_step.2")}</li><li>{t("name_step.3")}</li></ol>
          : <>
            <div className={styles.sec}>{t("prints_sections")}</div>
            {s.sectionsError && s.sections.length === 0 && (
              <div className={styles.line} role="alert">
                <span className={styles.warnText}>{t(s.sectionsError)}</span>
                {retryHelps(s.sectionsError) && <Button touch={touch} data-help="obvious" onClick={s.retrySections}>{t("retry")}</Button>}
              </div>
            )}
            {s.sections.map((x) => {
              const name = pickText(x.name, language);
              return (
                <div key={x.id} className={styles.line}>
                  <Switch on={c.sections.some((y) => y.idMenu === x.id)} label={name} touch={touch} data-help="section" disabled={s.saving}
                    onChange={(on) => void s.toggle(c, x, name, on)} className={styles.switchRow} />
                </div>
              );
            })}
            <div className={styles.sec}>{t("bills_section")}</div>
            <div className={styles.line}>
              <Switch on={c.printsBills} label={t("bills_switch")} touch={touch} data-help="bills" disabled={s.saving}
                onChange={(on) => void s.toggleBills(c, on)} className={styles.switchRow} />
            </div>
          </>}
      </div>
      <div className={styles.acts}>
        {c.found === false && <Button variant="quietDanger" touch={touch} data-help="forget" onClick={(e) => s.askForget(c, e.currentTarget.getBoundingClientRect())}>{t("forget")}</Button>}
        {c.found && <Button touch={touch} loading={s.testing} data-help="test" onClick={() => s.test(c)}>{t("test")}</Button>}
        <Button variant={c.id === null ? "primary" : undefined} touch={touch} data-help="name" onClick={(e) => s.askName(c, e.currentTarget.getBoundingClientRect())}>
          {t(c.id === null ? "name_it" : "name_paper")}</Button>
      </div>
    </aside>
  );
}

/** A printer's name and its paper: named for the first time, or changed. */
export function NameWindow({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const w = s.naming;
  const shown = useLast(w);
  return (
    <Modal help={null} open={!!w} onClose={s.closeName} title={shown ? t(shown.row.id === null ? "name_title" : "name_paper") : ""} icon={shown?.row.id === null ? Printer : Pencil}
      context={shown ? `${t("title")} · ${isolate(shown.row.name)}` : ""} closeLabel={t("close")} origin={w?.from}
      footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.saveName()}>{t("save")}</Button>}>
      <div className={styles.form}>
        <Input label={t("field.name")} touch={touch} maxLength={60} value={shown?.name ?? ""} onChange={(e) => s.setName({ name: e.target.value })}
          onKeyDown={(e) => { if (e.key === "Enter" && !s.busy) void s.saveName(); }} />
        <Choice label={t("paper")} value={shown?.paperMm ?? 80} touch={touch} fill data-help="paper" onPick={(paperMm) => s.setName({ paperMm })}
          options={PAPERS.map((n) => ({ id: n, label: t("mm", { n }) }))} />
        <p className={styles.hint}>{t("paper_hint")}</p>
        <Reveal show={!!s.problem} gap={12}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.problem ? t(errorKey(s.problem)) : ""}</p></Reveal>
      </div>
    </Modal>
  );
}

/** Forgetting a printer the shop computer no longer finds: its name goes, and its sections stop printing on it. */
export function ForgetWindow({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const w = s.forgetting;
  const shown = useLast(w);
  return (
    <Modal help={null} open={!!w} onClose={s.closeForget} tone="danger" title={shown ? t("forget_title", { printer: shown.row.name }) : ""} icon={Trash2} context={t("title")}
      closeLabel={t("close")} origin={w?.from}
      footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="forget-confirm" onClick={() => void s.forget()}>{t("forget")}</Button>}>
      <div className={styles.form}>
        <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("forget_warning")}</p>
        <Reveal show={!!s.problem} gap={12}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.problem ? t(errorKey(s.problem)) : ""}</p></Reveal>
      </div>
    </Modal>
  );
}
