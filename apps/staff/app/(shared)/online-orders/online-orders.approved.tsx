// apps/staff/app/(shared)/online-orders/online-orders.approved.tsx — the Approved part of the Online orders page, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27): Waiting / Approved at the start of the top bar; the approved takeaway
// and delivery orders on their way as the shared Table (Bill, Customer, Type, Step, Total; 50 at a time, sorted by the
// heading tapped), on the tablet and phone a list; the order picked in the detail column (its bill, phone, address, total,
// its steps; Cancel order while it is not on the way, and its next step); and the cancel window. Props in, callbacks out.
import { businessZone } from "@fasolya/services/zone";
import { AnimatePresence } from "motion/react";
import { ArrowLeft, ArrowRight, Ban, ChevronLeft, ChevronRight, PackageCheck, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatDateTime, formatMoney, formatNumber, isolate, type Language } from "@fasolya/ui/i18n";
import { nextStep, type ApprovedOrder } from "@fasolya/services/online-orders";
import { errorKey, type OnlineOrdersState } from "./online-orders.logic.ts";
import styles from "./online-orders.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { onlineOrdersWindows } from "./online-orders.help.ts";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: OnlineOrdersState };

// times in the business's own time zone (zone.ts), wherever the device is
const time = (d: Date, language: Language) => formatDateTime(d, language, businessZone(),
  { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
const who = (t: T, o: ApprovedOrder) => o.customer || o.phone || t("approved.no_name");
const tone = (o: ApprovedOrder) => (o.step === "preparing" ? styles.badgeWait : o.step === "done" ? styles.badgeReady : styles.badgeWay);

/** Waiting or Approved, as Apple's segmented switch at the start of the top bar. */
export function ViewStrip({ t, s }: Pick<P, "t" | "s">) {
  return <TileStrip label={t("view.label")} data-help="orders-view" tiles={(["waiting", "approved"] as const).map((v) => ({ id: v, label: t(`view.${v}`) }))}
    selected={s.view} onPick={(id) => s.setView(id as typeof s.view)} />;
}

const columns = (t: T): Column[] => [{ id: "bill", label: t("approved.col.bill"), sortable: true }, { id: "customer", label: t("approved.col.customer") },
  { id: "type", label: t("approved.col.type"), sortable: true }, { id: "step", label: t("approved.col.step"), sortable: true },
  { id: "total", label: t("approved.col.total"), end: true, sortable: true }];
const empty = (t: T) => <div className={styles.empty}><Icon icon={PackageCheck} /><p>{t("approved.empty")}</p></div>;
function Failed({ t, s, touch }: Pick<P, "t" | "s"> & { touch: boolean }) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.approved.loadError ?? "error.UNKNOWN")}</p>
    {retryHelps(s.approved.loadError) && <Button touch={touch} data-help="obvious" onClick={s.approved.retry}>{t("try_again")}</Button>}</div>;
}
const money = (s: OnlineOrdersState, n: number, language: Language) => formatMoney(n, s.currency.code, language);

/** The large screen: the approved orders in the shared Table, as designed. */
export function ApprovedTable({ t, language, s }: P) {
  const a = s.approved;
  if (a.loadError) return <Failed t={t} s={s} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={a.sort} onSort={a.setSort} paging={a.paging} empty={!a.loading && a.rows.length === 0 && empty(t)}>
      {a.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={5}><Skeleton height={20} radius={6} /></td></tr>)}
      {a.rows.map((o) => (
        <tr key={o.id} data-help="approved-order" aria-selected={a.current?.id === o.id} tabIndex={0} onClick={() => a.pick(o.id)}
          onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); a.pick(o.id); } }}>
          <td className="numeric"><b>#{formatNumber(o.idBill, language)}</b></td>
          <td>{isolate(who(t, o))}<div className={styles.subCell}>{time(o.since, language)}</div></td>
          <td>{t(`type.${o.orderType}`)}</td>
          <td><span className={`${styles.badge} ${tone(o)}`}>{t(`approved.step.${o.step}`)}</span></td>
          <td className={`numeric ${styles.r}`}>{money(s, o.total, language)}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same orders as one rounded list, its sort and "3 of 3" above it. */
export function ApprovedList({ t, language, s, rtl, chosen = true }: P & { rtl: boolean; chosen?: boolean }) {
  const a = s.approved;
  if (a.loadError) return <Failed t={t} s={s} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  if (!a.loading && a.rows.length === 0) return empty(t);   // nothing to show: the message alone, centred in the page's part (STRICT SCREEN RULES 23)
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={a.sort} onSort={a.setSort} />
        {a.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, a.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {a.loading && [0, 1].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {a.rows.map((o, i) => (
            <ListRow key={o.id} index={i}>
              <button type="button" className={`${styles.insetRow} ${chosen && a.current?.id === o.id ? styles.sel : ""}`} data-help="approved-order"
                aria-pressed={chosen ? a.current?.id === o.id : undefined} onClick={() => a.pick(o.id)}>
                <span className={styles.rowText}><span className={styles.name}>{isolate(who(t, o))}</span>
                  <span className={styles.subCell}>#{formatNumber(o.idBill, language)} · {t(`type.${o.orderType}`)} · {time(o.since, language)}</span></span>
                <span className={`${styles.badge} ${tone(o)}`}>{t(`approved.step.${o.step}`)}</span>
                <span className={styles.chev}><Icon icon={Next} size={16} /></span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <PageEnd t={t} language={language} paging={a.paging} />
    </>
  );
}

/** Under the table: how many are loaded of how many. */
export function ApprovedLegend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}><span>{t("approved.legend", { n: loadedOf(t, language, s.approved.paging) })}</span></div>;
}

/** The order picked, in the detail column (on the phone, its own screen with Back): its bill, phone, address, total and
 *  steps; Cancel order while it is not yet on the way, and its next step. */
export function ApprovedDetail({ t, language, s, touch, back }: P & { touch: boolean; back?: { rtl: boolean } }) {
  const a = s.approved;
  const o = a.current;
  if (!o) return <aside className={styles.detail}>{!a.loading && <div aria-hidden={a.rows.length === 0} className={`${styles.empty} ${a.rows.length > 0 ? "" : styles.quiet}`}><Icon icon={PackageCheck} /><p>{t("approved.pick")}</p></div>}</aside>;
  const steps = (["preparing", "done", ...(o.orderType === "delivery" ? ["shipping"] : [])] as const);
  const at = steps.indexOf(o.step as never);
  const line = (k: string, v: React.ReactNode) => <div className={styles.row}><span className={styles.dim}>{k}</span><b>{v}</b></div>;
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <button type="button" className={styles.back} data-help="back" onClick={() => a.pick(null)}>
          <Icon icon={back.rtl ? ArrowRight : ArrowLeft} size={16} />{t("title")}</button>}
        <span className={styles.headSub}>{t(`type.${o.orderType}`)} · {t(`approved.step.${o.step}`)} · {time(o.since, language)}</span>
        <b className={styles.headTitle}>{isolate(who(t, o))}</b>
      </div>
      <div className={styles.lines}>
        {line(t("approved.col.bill"), `#${formatNumber(o.idBill, language)}`)}
        {o.phone && line(t("approved.phone"), <span dir="ltr">{o.phone}</span>)}
        {o.address && line(t("approved.address"), isolate(o.address))}
        {line(t("approved.col.total"), money(s, o.total, language))}
        {o.paid > 0 && line(t("approved.paid"), money(s, o.paid, language))}
        <div className={styles.sec}>{t("approved.steps")}</div>
        {steps.map((k, i) => (
          <div key={k} className={styles.row}><span>{t(`approved.step.${k}`)}</span><span className={styles.dim}>{i < at ? "✓" : i === at ? t("approved.now") : ""}</span></div>
        ))}
      </div>
      <div className={styles.acts}>
        {o.step !== "shipping" && <Button variant="danger" touch={touch} data-help="order-cancel"
          onClick={(e) => a.openCancel(o, e.currentTarget.getBoundingClientRect())}>{t("approved.cancel")}</Button>}
        <Button variant="primary" touch={touch} loading={a.moving} data-help="order-next" onClick={() => void a.move(o)}>{t(`approved.next.${nextStep(o)}`)}</Button>
      </div>
    </aside>
  );
}

/** Cancelling an approved order: the reason the customer sees and whether the food was already made; refused while
 *  something was paid (REFUND_FIRST). */
export function CancelOrderWindow({ t, language, s, touch }: P & { touch: boolean }) {
  const a = s.approved;
  const c = a.cancelling;
  return (
    <Modal help={{ of: onlineOrdersWindows.windows.cancel, t }} open={!!c} onClose={a.closeCancel} tone="danger" icon={Ban} closeLabel={t("close")} origin={c?.from}
      title={c ? t("approved.cancel_title", { n: formatNumber(c.order.idBill, language) }) : ""} context={t("title")}
      footer={<Button variant="danger" touch={touch} loading={a.busy} data-help="order-cancel-save" onClick={() => void a.cancel()}>{t("approved.cancel")}</Button>}>
      <div className={styles.form}>
        <Input label={t("approved.reason")} touch={touch} maxLength={300} value={a.reason} onChange={(e) => a.setReason(e.target.value)} />
        <Switch on={a.wasted} label={t("approved.wasted")} touch={touch} data-help="order-wasted" onChange={a.setWasted} />
        <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("approved.cancel_warning")}</p>
        <Reveal show={!!a.problem} gap={12}><p className={styles.problem} role="alert"><Icon icon={TriangleAlert} />{a.problem ? t(errorKey(a.problem)) : ""}</p></Reveal>
      </div>
    </Modal>
  );
}
