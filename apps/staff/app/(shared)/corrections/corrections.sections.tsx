// apps/staff/app/(shared)/corrections/corrections.sections.tsx — the Corrections page's parts and windows, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27): Today / 7 days / 30 days and the bill-number search at the end of the
// top bar; the closed bills as the shared Table (Bill, Closed, Where, Total; newest first, 50 at a time), on the tablet and
// phone a list; the bill picked in the detail column (its items and total, its money rows: a payment taps open its fix;
// Items back and Money back); and the windows (money back, items back, fix a payment), each listing the people on the bill's
// tab, ticked, with what they still owe (SEVERAL ON THE TAB RULE). Above the bills, only while there are some, overpaid
// bills (late online payments on reservation_transaction, type = 'overpayment', 0424) with Return overpayment. Props in, callbacks out.
import { businessZone } from "@fasolya/services/zone";
import { AnimatePresence } from "motion/react";
import { Banknote, ChevronLeft, ChevronRight, CreditCard, Landmark, Minus, Plus, Receipt, RotateCcw, TriangleAlert, Undo2, Wallet } from "lucide-react";
import { AmountPad } from "@fasolya/ui/components/AmountPad";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { amountText, formatDateTime, formatMoney, formatNumber, formatQuantity, groupAmount, isolate, parseAmount, ungroupAmount, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import type { BillDetail, Currency } from "@fasolya/services/bills";
import type { ClosedBill, ClosedPeriod, OverpaidBill } from "@fasolya/services/corrections";
import { errorKey, fixable, type CorrectionsState } from "./corrections.logic.ts";
import { activeChangesOf, canRevalue, exactChangeFor, fixNetDelta, parseChangeAmount } from "./corrections.pin.ts";
import { backStep } from "./corrections.items.ts";
import styles from "./corrections.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { BackLink } from "@fasolya/ui/components/BackLink";
import { SearchField as SharedSearch } from "@fasolya/ui/components/SearchField";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: CorrectionsState; touch: boolean };

// times in the business's own time zone (zone.ts), wherever the device is
const when = (d: Date, language: Language) => formatDateTime(d, language, businessZone(),
  { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
// no table = takeaway, as on every page (isTakeaway in shared/services/bills.ts); a delivery keeps its own word
const where = (t: T, language: Language, b: { orderType: string; placeNumber?: number | null }) =>
  (b.placeNumber ? t("table_n", { n: formatNumber(b.placeNumber, language) }) : t(`type.${b.orderType === "on_site" ? "takeaway" : b.orderType}`));
const METHODS = [{ id: "cash" as const, icon: Banknote }, { id: "card" as const, icon: CreditCard }, { id: "transfer" as const, icon: Landmark }];

/** Today / 7 days / 30 days, as Apple's segmented switch. */
export function PeriodStrip({ t, s }: Pick<P, "t" | "s">) {
  return <TileStrip label={t("period.label")} data-help="period" tiles={(["today", "7_days", "30_days"] as const).map((p) => ({ id: p, label: t(`period.${p}`) }))}
    selected={s.period} onPick={(id) => s.setPeriod(id as ClosedPeriod)} />;
}

/** The bill-number search: a number finds that bill in any period. */
export function NumberSearch({ t, s, wide = false }: Pick<P, "t" | "s"> & { wide?: boolean }) {
  return (
    <SharedSearch label={t("search")} value={s.search} onChange={s.setSearch} width={150} wide={wide} inputMode="numeric" />
  );
}

const columns = (t: T): Column[] => [{ id: "bill", label: t("col.bill"), sortable: true }, { id: "closed", label: t("col.closed"), sortable: true },
  { id: "where", label: t("col.where"), sortable: true }, { id: "total", label: t("col.total"), end: true, sortable: true }];
function Failed({ t, text, retry, touch }: { t: T; text: string; retry: () => void; touch: boolean }) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(text)}</p>
    {retryHelps(text) && <Button touch={touch} data-help="obvious" onClick={retry}>{t("retry")}</Button>}</div>;
}
const empty = (t: T, s: CorrectionsState) => <div className={styles.empty}><Icon icon={Receipt} /><p>{t(s.search.trim() ? "empty_search" : "empty")}</p></div>;
const total = (s: CorrectionsState, b: ClosedBill, language: Language) => {
  const n = s.detail && s.detail.id === b.id ? s.detail.finalTotal : b.finalTotal;   // the bill picked shows its total after a correction
  return s.base ? formatMoney(n, s.base.code, language) : formatNumber(n, language);
};

/** The large screen: the closed bills in the shared Table, as designed. */
export function BillTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} text={s.loadError} retry={s.retry} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging} empty={!s.loading && s.rows.length === 0 && empty(t, s)}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={4}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.rows.map((b) => (
        <tr key={b.id} data-help="bill" aria-selected={s.current?.id === b.id} tabIndex={0} onClick={() => s.pick(b.id)}
          onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(b.id); } }}>
          <td className="numeric"><b className={styles.cellName}>#{b.id}</b></td>
          <td className="numeric">{when(b.closedAt, language)}</td>
          <td>{where(t, language, b)}</td>
          <td className={`numeric ${styles.r}`}>{total(s, b, language)}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same bills as one rounded list, its sort and "5 of 5" above it. */
export function BillList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Failed t={t} text={s.loadError} retry={s.retry} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  if (!s.loading && s.rows.length === 0) return empty(t, s);   // nothing to show: the message alone, centred in the page's part (STRICT SCREEN RULES 23)
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.loading && [0, 1].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.rows.map((b, i) => (
            <ListRow key={b.id} index={i}>
              <button type="button" className={`${styles.insetRow} ${chosen && s.current?.id === b.id ? styles.sel : ""}`} data-help="bill"
                aria-pressed={chosen ? s.current?.id === b.id : undefined} onClick={() => s.pick(b.id)}>
                <span className={styles.rowText}><b className={styles.cellName}>#{b.id}</b>
                  <span className={styles.subCell}>{where(t, language, b)} · {when(b.closedAt, language)}</span></span>
                <span className={`numeric ${styles.amount}`}>{total(s, b, language)}</span>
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

const overpaidMoney = (s: CorrectionsState, o: OverpaidBill, language: Language) => {
  const c = s.currencyOf(o.idCurrency) ?? s.base;
  return c ? formatMoney(o.overpaid, c.code, language) : formatNumber(o.overpaid, language);
};
const overpaidLine = (t: T, language: Language, o: OverpaidBill) =>
  [t("bill_n", { n: String(o.idBill) }), where(t, language, o), o.note, when(o.paidAt, language)].filter(Boolean).join(" · ");

/** Overpaid reservations on reservation_transaction (type = 'overpayment', 0424). */
export function OverpaidBills({ t, language, s, touch }: P) {
  const showError = s.overpaid.length === 0 && !!s.overpaidError && s.overpaidError !== s.loadError;
  return (
    <Reveal show={s.overpaid.length > 0 || showError}>
      <section className={styles.late} aria-label={t("overpayment.title")}>
        <div className={styles.sec}>{t("overpayment.title")}</div>
        {showError ? (
          <div className={styles.lateRow} role="alert">
            <span className={styles.subCell}>{t(s.overpaidError!)}</span>
            {retryHelps(s.overpaidError) && <Button touch={touch} data-help="obvious" onClick={s.retryOverpaid}>{t("retry")}</Button>}
          </div>
        ) : (
          <div className={styles.lateList}>
            {s.overpaid.map((o) => (
              <div key={o.idBill} className={styles.lateRow}>
                <span className={styles.rowText}><b className={`numeric ${styles.cellName}`}>{overpaidMoney(s, o, language)}</b>
                  <span className={styles.subCell}>{overpaidLine(t, language, o)}</span></span>
                <Button touch={touch} data-help="overpayment-back"
                  onClick={(e) => s.open({ kind: "overpayment_back", bill: o.idBill, overpaid: o.overpaid }, e.currentTarget.getBoundingClientRect())}>
                  {t("overpayment.button")}</Button>
              </div>
            ))}
          </div>
        )}
      </section>
    </Reveal>
  );
}

/** Under the table: how many are loaded of how many. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}>{!s.loadError && <span>{t("legend", { n: loadedOf(t, language, s.paging) })}</span>}</div>;   // a list that could not load has no count: "0 of 0" read as "none"
}

/** The bill picked, in the detail column (on the phone, its own screen with Back): its items and total, its money rows (a
 *  payment taps open its fix; a change row goes with its payment), Items back and Money back. */
export function BillDetailPart({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const c = s.current;
  if (!c) return <aside className={styles.detail}>{!s.loading && <div className={styles.empty}><Icon icon={Receipt} /><p>{t("pick")}</p></div>}</aside>;
  const d = s.detail?.id === c.id ? s.detail : null;
  const money = (n: number, cur = d?.base) => (cur ? formatMoney(n, cur.code, language) : formatNumber(n, language));
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <BackLink className={styles.back} rtl={back.rtl} label={t("title")} data-help="back" onClick={() => s.pick(null)} />}
        <span className={styles.headSub}>{where(t, language, c)} · {t("closed_at", { at: when(c.closedAt, language) })}</span>
        <b className={styles.headTitle}>{t("bill_n", { n: String(c.id) })}</b>
      </div>
      <div className={styles.lines}>
        {s.detailError && !d && <Failed t={t} text={s.detailError} retry={s.retryDetail} touch={touch} />}
        {!d && !s.detailError && [0, 1, 2].map((i) => <div key={i} className={styles.line}><Skeleton height={20} radius={6} /></div>)}
        {d && <>
          <div className={styles.sec}>{t("items")}</div>
          {d.lines.map((l) => (
            <div key={l.id} className={styles.line}><span>{formatQuantity(l.quantity, language)} × {isolate(pickText(l.name, language))}</span>
              <span className="numeric">{money(l.total)}</span></div>
          ))}
          {d.discount && <div className={styles.line}><span className={styles.subCell}>{t("discount")}</span><span className="numeric"><bdi dir="ltr">{`−${money(d.total - d.finalTotal)}`}</bdi></span></div>}
          <div className={styles.line}><b>{t("col.total")}</b><b className="numeric">{money(d.finalTotal)}</b></div>
          <div className={styles.sec}>{t("money")}</div>
          {d.money.filter((m) => !m.isReversal).map((m) => {
            const kindKey = m.isChange ? "change" : m.type === "debt" && m.amount < 0 ? "debt_off"
              : m.type === "overpayment" && m.amount < 0 ? "overpayment_back" : m.type;
            const minus = m.isChange || (m.type === "overpayment" && m.amount < 0);
            const sub = [m.method && t(`method.${m.method}`), m.customer?.name, m.type === "overpayment" && m.note].filter(Boolean).join(" · ");
            const body = <>
              {/* a debt row below 0 is what money back took off that person's debt; an overpayment row below 0 is what was returned */}
              <span className={styles.rowText}><span>{t(`kind.${kindKey}`)}{m.cancelled && <> <span className={styles.badgeOff}>{t("cancelled")}</span></>}</span>
                {sub && <span className={styles.subCell}>{sub}</span>}</span>
              <span className="numeric"><bdi dir="ltr">{`${minus ? "−" : ""}${money(Math.abs(m.amount), m.currency)}`}</bdi></span></>;
            return fixable(m)
              ? <button key={m.id} type="button" className={styles.moneyRow} data-help="fix-payment" onClick={(e) => s.open({ kind: "fix", money: m }, e.currentTarget.getBoundingClientRect())}>
                  {body}<span className={`${styles.chev} ${styles.flip}`}><Icon icon={ChevronRight} size={16} /></span></button>
              : <div key={m.id} className={`${styles.line} ${m.cancelled ? styles.faded : ""}`}>{body}</div>;
          })}
        </>}
      </div>
      <div className={styles.acts}>
        {d && s.detailOverpaid > 0 && (
          <Button variant="primary" touch={touch} data-help="overpayment-back"
            onClick={(e) => s.open({ kind: "overpayment_back", bill: d.id, overpaid: s.detailOverpaid }, e.currentTarget.getBoundingClientRect())}>
            {t("overpayment.button")}</Button>
        )}
        <Button touch={touch} data-help="items-back" disabled={!d || d.lines.length === 0} onClick={(e) => s.open({ kind: "items_back" }, e.currentTarget.getBoundingClientRect())}>{t("items_back")}</Button>
        <Button variant={s.detailOverpaid > 0 ? undefined : "primary"} touch={touch} data-help="money-back" disabled={!d} onClick={(e) => s.open({ kind: "money_back" }, e.currentTarget.getBoundingClientRect())}>{t("money_back")}</Button>
      </div>
    </aside>
  );
}

/** `text`: this window's own words for the code, where the page's would send staff the wrong way. */
function Problem({ t, code, text }: { t: T; code: string | null; text?: string }) {
  return <Reveal show={!!code} gap={12}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? t(text ?? errorKey(code)) : ""}</p></Reveal>;
}
/** Off whose tab the money comes first (SEVERAL ON THE TAB RULE, 0253): everyone on the bill's tab who still owes on it, ticked,
 *  the first put on it first. Untick to leave a tab as it is; a part typed comes off exactly, an empty one takes all they owe of
 *  what goes back. Example: Ali owes 40,000 and Omar 10,000; 30,000 back with Omar unticked comes off Ali's tab only. */
function TabChoice({ t, language, s, touch, base }: P & { base: Currency }) {
  if (s.tab.length === 0) return null;
  return (
    <div className={styles.tab}>
      <span className={styles.label}>{t("tab.title")}</span>
      <div className={styles.tabList}>
        {s.tab.map((p) => {
          const f = s.form.tab[p.id] ?? {};
          return (
            <div key={p.id} className={styles.tabRow}>
              <div className={styles.tabHead}>
                <Switch on={!f.off} label={isolate(p.name)} touch={touch} data-help="tab-person" onChange={(on) => s.setTab(p.id, { off: !on })} />
                <span className={`numeric ${styles.subCell}`}>{t("tab.owes", { amount: formatMoney(p.owes, base.code, language) })}</span>
              </div>
              <Reveal show={!f.off} gap={8}>
                <Input label={t("tab.amount")} touch={touch} inputMode="decimal" maxLength={20} value={f.amount ?? ""}
                  onChange={(e) => s.setTab(p.id, { amount: e.target.value })} />
              </Reveal>
            </div>
          );
        })}
      </div>
      <p className={styles.hint}>{t("tab.hint")}</p>
    </div>
  );
}
function Method({ t, s, touch, label }: Pick<P, "t" | "s" | "touch"> & { label: string }) {
  return <Choice label={label} value={s.form.method} data-help="method" touch={touch} fill onPick={(v) => s.setForm("method", v)}
    options={METHODS.map((m) => ({ id: m.id, label: t(`method.${m.id}`), icon: m.icon }))} />;
}
/** The currency the money goes back in, any the business uses (REFUND CURRENCY RULE, 0276); only when it uses more than one.
 *  Example: a guest who paid in dollars gets dollars back, and the dollar drawer, not the dinar one, gives them. */
function BackCurrency({ t, s, touch, d }: Pick<P, "t" | "s" | "touch"> & { d: BillDetail }) {
  // only currencies the owner set a rate for: the database converts at that rate, staff never type one
  const list = d.currencies.filter((c) => c.isBase || d.rates[c.id] !== undefined);
  return (
    <Reveal show={list.length > 1} gap={12}>
      <Choice label={t("back_in")} value={s.form.idCurrency ?? d.base.id} data-help="back-currency" touch={touch} fill
        onPick={(v) => s.setForm("idCurrency", v)} options={list.map((c) => ({ id: c.id, label: c.code }))} />
    </Reveal>
  );
}

export function CorrectionWindows({ t, language, s, touch }: P) {
  const w = s.win;
  const d = s.detail;
  const fix = w?.kind === "fix" ? w.money : null;
  const fixShow = useLast(fix);
  const ovShow = useLast(w?.kind === "overpayment_back" ? w : null);
  const why = <Input label={t("why")} touch={touch} maxLength={500} value={s.form.note} onChange={(e) => s.setForm("note", e.target.value)} />;
  return (
    <>
      <Modal frozen={s.frozen} help={null} open={w?.kind === "money_back"} onClose={s.close} title={t("money_back_title", { n: d ? String(d.id) : "" })} icon={Wallet}
        context={t("title")} closeLabel={t("close")} origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="money-back-save" onClick={() => void s.saveMoneyBack()}>{t("give_back")}</Button>}>
        {d && (
          <div className={styles.wrap}><div className={styles.grid2}>
            <div className={styles.form}>
              <TabChoice t={t} language={language} s={s} touch={touch} base={d.base} />
              <Method t={t} s={s} touch={touch} label={t("given_back_by")} />
              <BackCurrency t={t} s={s} touch={touch} d={d} />
              {why}
              <p className={styles.hint}>{t("money_back_hint")}</p>
              <Reveal gap={12} show={s.offFirst > 0}><p className={styles.hint}>{t("debt_first", { amount: d ? formatMoney(s.offFirst, d.base.code, language) : "" })}</p></Reveal>
              <Problem t={t} code={s.problem} />
            </div>
            <AmountPad value={s.form.amount} onChange={(v) => s.setForm("amount", v)} label={t("give_back")} currency={d.base.code}
              eraseLabel={t("erase")} touch={touch} />
          </div></div>
        )}
      </Modal>

      <Modal frozen={s.frozen} help={null} open={w?.kind === "items_back"} onClose={s.close} title={t("items_back_title", { n: d ? String(d.id) : "" })} icon={Undo2}
        context={t("title")} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="items-back-save" onClick={() => void s.saveItemsBack()}>{t("take_back")}</Button>}>
        {d && (
          <div className={styles.form}>
            <div className={styles.steps}>
              {d.lines.map((l) => {
                const n = s.form.back[l.id] ?? 0;
                return (
                  <div key={l.id} className={styles.stepRow}>
                    <span className={styles.rowText}><span>{isolate(pickText(l.name, language))}</span>
                      <span className={styles.subCell}>{t("of_n", { n: formatQuantity(l.quantity, language) })}</span></span>
                    <span className={styles.stepper}>
                      <Button touch={touch} data-help="items-count" aria-label={t("less")} disabled={n <= 0} onClick={() => s.setBack(l.id, backStep(n, l.quantity, -1))}><Icon icon={Minus} /></Button>
                      <b className={`numeric ${styles.count}`}>{formatQuantity(n, language)}</b>
                      <Button touch={touch} data-help="items-count" aria-label={t("more_one")} disabled={n >= l.quantity} onClick={() => s.setBack(l.id, backStep(n, l.quantity, 1))}><Icon icon={Plus} /></Button>
                    </span>
                  </div>
                );
              })}
            </div>
            <Switch on={s.form.toStock} label={t("to_stock")} touch={touch} data-help="to-stock" onChange={(on) => s.setForm("toStock", on)} />
            <TabChoice t={t} language={language} s={s} touch={touch} base={d.base} />
            <Reveal gap={12} show={s.offFirst > 0}><p className={styles.hint}>{t("debt_first", { amount: d ? formatMoney(s.offFirst, d.base.code, language) : "" })}</p></Reveal>
            <Method t={t} s={s} touch={touch} label={t("money_given_back_by")} />
            <BackCurrency t={t} s={s} touch={touch} d={d} />
            {why}
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>

      {/* Returning an overpayment recorded on reservation_transaction (0424) */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "overpayment_back"} onClose={s.close}
        title={t("overpayment.window_title", { n: ovShow ? String(ovShow.bill) : "" })} icon={Wallet}
        context={t("title")} closeLabel={t("close")} origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} disabled={!d || (ovShow !== null && d.id !== ovShow.bill)}
          data-help="overpayment-back-save" onClick={() => void s.saveOverpaymentBack()}>{t("give_back")}</Button>}>
        {ovShow && (
          d && d.id === ovShow.bill ? (
            <div className={styles.wrap}><div className={styles.grid2}>
              <div className={styles.form}>
                <Method t={t} s={s} touch={touch} label={t("given_back_by")} />
                <BackCurrency t={t} s={s} touch={touch} d={d} />
                {why}
                <p className={styles.hint}>{t("overpayment.hint", { amount: formatMoney(ovShow.overpaid, d.base.code, language) })}</p>
                <Problem t={t} code={s.problem} text={s.problem === "REFUND_MORE_THAN_PAID" ? "overpayment.too_much" : undefined} />
              </div>
              <AmountPad value={s.form.amount} onChange={(v) => s.setForm("amount", v)} label={t("give_back")} currency={d.base.code}
                eraseLabel={t("erase")} touch={touch} />
            </div></div>
          ) : s.detailError ? (
            <Failed t={t} text={s.detailError} retry={s.retryDetail} touch={touch} />
          ) : (
            <div className={styles.form}>{[0, 1, 2].map((i) => <Skeleton key={i} height={24} radius={8} />)}</div>
          )
        )}
      </Modal>

      <Modal frozen={s.frozen} help={null} open={!!fix} onClose={s.close} title={t("fix_title", { n: d ? String(d.id) : "" })} icon={RotateCcw} context={t("title")}
        closeLabel={t("close")} origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="fix-save" onClick={() => void s.saveFix()}>{t("fix_it")}</Button>}>
        {fixShow && (() => {
          const fixChanges = d ? activeChangesOf(fixShow, d.money) : [];
          const oldChange = fixChanges[0] ?? null;
          const rated = d ? d.currencies.filter((c) => c.isBase || d.rates[c.id] !== undefined) : [];
          const payCurrencies = rated.some((c) => c.id === fixShow.currency.id) ? rated : [fixShow.currency, ...rated];
          const payCurId = s.form.todaysRate ? fixShow.currency.id : (s.form.payCurrency ?? fixShow.currency.id);
          const payCur = payCurrencies.find((c) => c.id === payCurId) ?? fixShow.currency;
          const otherCurrencies = (() => {
            const list = rated.filter((c) => c.id !== payCur.id);
            if (oldChange && oldChange.currency.id !== payCur.id && !list.some((c) => c.id === oldChange.currency.id)) list.unshift(oldChange.currency);
            return list;
          })();
          const changeCurId = otherCurrencies.some((c) => c.id === s.form.changeCurrency) ? s.form.changeCurrency! : otherCurrencies[0]?.id ?? null;
          const changeCur = otherCurrencies.find((c) => c.id === changeCurId) ?? null;
          const parsedAmt = parseAmount(s.form.amount);
          const parsedChg = s.form.method === "cash" ? parseChangeAmount(s.form.changeAmount) : 0;
          const net = d && !s.form.todaysRate && parsedAmt && parsedChg !== null
            ? fixNetDelta(fixShow, fixChanges, { idCurrency: payCur.id, amount: parsedAmt, changeAmount: parsedChg, changeIdCurrency: parsedChg > 0 ? changeCurId : null }, d)
            : null;
          const exactChg = d && !s.form.todaysRate && s.form.method === "cash" && parsedAmt && changeCur
            ? exactChangeFor(fixShow, fixChanges, parsedAmt, payCur.id, changeCur.id, d)
            : null;
          return (
            <div className={styles.wrap}><div className={styles.grid2}>
              <div className={styles.form}>
                <p className={styles.hint}>{oldChange
                  ? t("fix_was_change", { what: t(`method.${fixShow.method}`), amount: formatMoney(fixShow.amount, fixShow.currency.code, language),
                    change: formatMoney(Math.abs(oldChange.amount), oldChange.currency.code, language), at: when(fixShow.createdAt, language) })
                  : t("fix_was", { what: t(`method.${fixShow.method}`), amount: formatMoney(fixShow.amount, fixShow.currency.code, language),
                    at: when(fixShow.createdAt, language) })}</p>
                <Method t={t} s={s} touch={touch} label={t("paid_by")} />
                {/* Cash change back in another currency (0447): editable or cleared; hidden when recounting at today's rate */}
                <Reveal show={!s.form.todaysRate && s.form.method === "cash" && !!changeCur} gap={12}>
                  <div className={styles.form}>
                    <Reveal show={otherCurrencies.length > 1} gap={0}>
                      <Choice label={t("change_in")} value={changeCurId ?? 0} data-help="fix-change-currency" touch={touch} fill
                        onPick={(v) => s.setForm("changeCurrency", v)} options={otherCurrencies.map((c) => ({ id: c.id, label: c.code }))} />
                    </Reveal>
                    <Input label={t("change_back", { c: changeCur?.code ?? "" })} touch={touch} inputMode="decimal" dir="ltr"
                      value={groupAmount(s.form.changeAmount)} onChange={(e) => s.setForm("changeAmount", ungroupAmount(e.target.value))} />
                    <Reveal show={exactChg !== null && exactChg > 0 && exactChg !== parsedChg} gap={0}>
                      <div className={styles.changeExact}>
                        <Button touch={touch} data-help="fix-change-exact"
                          onClick={() => { if (exactChg !== null) s.setForm("changeAmount", amountText(exactChg)); }}>
                          {t("change_exact", { n: changeCur ? formatMoney(exactChg ?? 0, changeCur.code, language) : "" })}</Button>
                      </div>
                    </Reveal>
                  </div>
                </Reveal>
                {/* WRONG RATE CORRECTION RULE: payment or linked change in another currency has a rate to count again */}
                <Reveal show={canRevalue(fixShow, d?.money ?? [])} gap={12}>
                  <Switch on={s.form.todaysRate} label={t("todays_rate")} touch={touch} data-help="todays-rate" onChange={s.setTodaysRate} />
                </Reveal>
                {d && <Reveal show={((net?.delta ?? 0) > 0) || (s.form.todaysRate && canRevalue(fixShow, d.money))} gap={12}><TabChoice t={t} language={language} s={s} touch={touch} base={d.base} /></Reveal>}
                {why}
                <p className={styles.hint}>{t("fix_hint")}</p>
                <Problem t={t} code={s.problem} />
              </div>
              <AmountPad value={s.form.amount} onChange={(v) => s.setForm("amount", v)} label={t("amount")} currency={payCur.code}
                eraseLabel={t("erase")} touch={touch}
                currencies={!s.form.todaysRate && payCurrencies.length > 1 ? payCurrencies : undefined}
                currencyId={payCur.id} onCurrency={s.setFixCurrency} currencyLabel={t("currency")} />
            </div></div>
          );
        })()}
      </Modal>
    </>
  );
}
