// apps/staff/app/(shared)/customers/customers.sections.tsx — the Customers page's parts, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27); each view arranges them: All, Owe and Off with the search and
// + Customer at the end of the top bar; the customers as the shared Table (large screen: Name, Phone, Note, Owes; 50 at a
// time, sorted by the heading tapped) or a list (tablet, phone); "12 of 12 customers · They owe: X" under it; the chosen
// customer in the detail column (what they owe, their note, their debts oldest first: a tap chooses the one Pay debt and
// Write off act on); and the windows (add or change a customer, take a debt payment, write off). Props in, callbacks out.
import { businessZone } from "@fasolya/services/zone";
import { AnimatePresence } from "motion/react";
import { Banknote, ChevronLeft, ChevronRight, CreditCard, HandCoins, Landmark, Pencil, Trash2, TriangleAlert, UserPlus, Users } from "lucide-react";
import { AmountPad } from "@fasolya/ui/components/AmountPad";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { Reveal, SmoothHeight } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatDateTime, formatMoney, formatNumber, isolate, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import { errorKey, type CustomersState } from "./customers.logic.ts";
import styles from "./customers.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { BackLink } from "@fasolya/ui/components/BackLink";
import { SearchField as SharedSearch } from "@fasolya/ui/components/SearchField";
import { useTapKey } from "@fasolya/ui/allowed";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: CustomersState; touch: boolean };
// the base currency unknown (its read failed): a dash, never an amount with a blank where its currency should be
const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, language) : "—");
// dates in the business's own time zone (zone.ts), wherever the device is
const day = (d: Date, language: Language) => formatDateTime(d, language, businessZone(), { day: "numeric", month: "short" });

/** All, Owe and Off in the top bar, each with its count. */
export function FilterStrip({ t, language, s }: Omit<P, "touch">) {
  const tiles = (["all", "owe", "off"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="customers-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

/** The search by name or phone: Apple's grey field (in the top bar; above the list on the phone). */
export function SearchField({ t, s, wide = false }: Pick<P, "t" | "s"> & { wide?: boolean }) {
  return (
    <SharedSearch label={t("search")} value={s.search} onChange={s.setSearch} width={170} wide={wide} />
  );
}

/** + Customer: small, at the end of the top bar (the phone: in its row). */
export function AddCustomer({ t, s, touch = false }: Pick<P, "t" | "s"> & { touch?: boolean }) {
  return (
    <Button variant="primary" touch={touch} className={touch ? undefined : styles.small} data-help="customer-add"
      onClick={(e) => s.open({ kind: "customer", customer: null }, e.currentTarget.getBoundingClientRect())}><Icon icon={UserPlus} size={touch ? 18 : 14} />{t("add")}</Button>
  );
}

function Problem({ t, code }: { t: T; code: string | null }) {
  return (
    <Reveal show={!!code} gap={12}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? t(errorKey(code)) : ""}</p>
    </Reveal>
  );
}
function LoadFailed({ t, s, touch }: Omit<P, "language">) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError ?? "")}</p>
    {retryHelps(s.loadError) && <Button touch={touch} data-help="obvious" onClick={s.retry}>{t("retry")}</Button>}</div>;
}
/** Nothing to show; "Tap Add customer" only for a login that may press it (useTapKey). */
function Empty({ t, s }: { t: T; s: CustomersState }) {
  const all = useTapKey("empty.all", "customer-add");
  return <div className={styles.empty}><Icon icon={Users} /><p>{t(s.search ? "empty.search" : s.filter === "all" ? all : `empty.${s.filter}`)}</p></div>;
}

const columns = (t: T): Column[] => [{ id: "name", label: t("col.name"), sortable: true }, { id: "phone", label: t("col.phone"), sortable: true },
  { id: "note", label: t("col.note"), sortable: true }, { id: "debt", label: t("col.owes"), end: true, sortable: true }];

/** The large screen: the customers in the shared Table, as designed. */
export function CustomerTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <LoadFailed t={t} s={s} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging} empty={!s.loading && s.shown.length === 0 && <Empty t={t} s={s} />}>
      {s.loading && [0, 1, 2, 3].map((i) => <tr key={i}><td colSpan={4}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.shown.map((c) => (
        <tr key={c.id} className={c.isActive ? "" : styles.off} data-help="customer" aria-selected={s.current?.id === c.id} tabIndex={0}
          onClick={() => s.pick(c.id)} onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(c.id); } }}>
          <td><b className={styles.cellName}>{isolate(c.name)}</b></td>
          <td className={styles.phoneCell}>{c.phone ? <bdi dir="ltr">{c.phone}</bdi> : "—"}</td>
          <td className={styles.subCell}>{c.note ? isolate(c.note) : ""}</td>
          <td className={`numeric ${styles.r}`}>{c.debt > 0 ? money(c.debt, s.base, language) : "—"}</td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same customers as one rounded list, its sort and "50 of 120" above it. */
export function CustomerList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <LoadFailed t={t} s={s} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  if (!s.loading && s.shown.length === 0) return <Empty t={t} s={s} />;   // nothing to show: the message alone, centred in the page's part (STRICT SCREEN RULES 23)
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.loading && [0, 1, 2].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.shown.map((c, i) => (
            <ListRow key={c.id} index={i}>
              <button type="button" className={`${styles.insetRow} ${chosen && s.current?.id === c.id ? styles.sel : ""} ${c.isActive ? "" : styles.off}`}
                data-help="customer" aria-pressed={chosen ? s.current?.id === c.id : undefined} onClick={() => s.pick(c.id)}>
                <span className={styles.rowText}><span className={styles.cellName}>{isolate(c.name)}</span>
                  <span className={styles.subCell}>{c.phone ? <bdi dir="ltr">{c.phone}</bdi> : t("no_phone")}</span></span>
                <span className={`numeric ${styles.amount}`}>{c.debt > 0 ? money(c.debt, s.base, language) : "—"}</span>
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

/** Under the table: how many are loaded of how many, and what every matching customer owes together. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return (
    <div className={styles.legend}><span>{t("legend", { n: loadedOf(t, language, s.paging) })}</span>
      <span className={`numeric ${styles.legendEnd}`}>{t("they_owe", { amount: money(s.owed, s.base, language) })}</span></div>
  );
}

/** The chosen customer in the detail column (on the phone, its own screen with Back): their phone, name and what they owe;
 *  their note; their debts, oldest first (a tap chooses the bill, marked with an orange edge); Edit, Write off and Pay debt. */
export function CustomerDetail({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const c = s.current;
  if (!c) return <aside className={styles.detail}>{!s.loading && <div className={styles.empty}><Icon icon={Users} /><p>{t("pick")}</p></div>}</aside>;
  const d = s.debt;
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <BackLink className={styles.back} rtl={back.rtl} label={t("title")} data-help="back" onClick={() => s.pick(null)} />}
        <span className={styles.headSub}>{c.phone ? <bdi dir="ltr">{c.phone}</bdi> : t("no_phone")}{c.isActive ? "" : ` · ${t("off")}`}</span>
        <b className={styles.headTitle}>{isolate(c.name)}</b>
        <span className={`numeric ${styles.headLine}`}>{c.debt > 0 ? t("owes", { amount: money(c.debt, s.base, language) }) : t("owes_nothing")}</span>
      </div>
      <div className={styles.lines}>
        {s.moneyError && <div className={styles.empty} role="alert"><p>{t("money_failed")}</p>
          {retryHelps(s.moneyError) && <Button touch={touch} data-help="obvious" onClick={() => s.retryMoney()}>{t("retry")}</Button>}</div>}
        {c.note && <><div className={styles.sec}>{t("col.note")}</div><div className={styles.row}><span className={styles.value}>{isolate(c.note)}</span></div></>}
        <div className={styles.sec}>{t("debts")}</div>
        {s.debtsError && <div className={styles.empty} role="alert"><p>{t(s.debtsError)}</p>
          {retryHelps(s.debtsError) && <Button touch={touch} data-help="obvious" onClick={() => s.retryDebts()}>{t("retry")}</Button>}</div>}
        {!s.debtsError && s.debts === null && [0, 1].map((i) => <div key={i} className={styles.row}><Skeleton height={20} radius={6} /></div>)}
        {s.debts?.length === 0 && <div className={styles.row}><span>{t("empty.debts")}</span></div>}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.debts?.map((x, i) => (
            <ListRow key={x.idBill} index={i}>
              <button type="button" className={`${styles.debt} ${d?.idBill === x.idBill ? styles.debtOn : ""}`} data-help="debt-pick"
                aria-pressed={d?.idBill === x.idBill} onClick={() => s.chooseDebt(x.idBill)}>
                <span className={styles.rowText}><span>{t("bill", { n: String(x.idBill) })}</span>
                  <span className={styles.subCell}>{t("since", { date: day(x.since, language) })}</span></span>
                <span className={`numeric ${styles.amount}`}>{money(x.owed, s.base, language)}</span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <div className={styles.acts}>
        <Button touch={touch} data-help="customer-edit" onClick={(e) => s.open({ kind: "customer", customer: c }, e.currentTarget.getBoundingClientRect())}>{t("edit")}</Button>
        {d && <Button touch={touch} variant="quietDanger" data-help="debt-write-off"
          onClick={(e) => s.open({ kind: "write_off", debt: d, customer: c }, e.currentTarget.getBoundingClientRect())}>{t("write_off")}</Button>}
        {d && <Button touch={touch} variant="primary" data-help="debt-pay"
          onClick={(e) => s.open({ kind: "pay", debt: d, customer: c }, e.currentTarget.getBoundingClientRect())}>{t("pay_debt")}</Button>}
      </div>
    </aside>
  );
}

const METHODS = [{ id: "cash" as const, icon: Banknote }, { id: "card" as const, icon: CreditCard }, { id: "transfer" as const, icon: Landmark }];

/** Every window of the page, placed once by each view. */
export function Windows({ t, language, s, touch }: P) {
  const w = s.win;
  const cw = w?.kind === "customer" ? w : null;
  const dw = w?.kind === "pay" || w?.kind === "write_off" ? w : null;
  const rm = w?.kind === "remove" ? w : null;
  const cwShow = useLast(cw);
  const dwShow = useLast(dw);
  const rmShow = useLast(rm);
  const c = s.payCurrency;
  return (
    <>
      <Modal frozen={s.frozen} help={null} open={!!cw} onClose={s.close} title={t(cwShow?.customer ? "edit_title" : "add")} icon={cwShow?.customer ? Pencil : UserPlus} context={t("title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<div className={styles.actions}>
          {cwShow?.customer && <Button variant="quietDanger" touch={touch} data-help="customer-remove" disabled={s.busy} onClick={() => s.askRemove()}>
            <Icon icon={Trash2} />{t("remove")}</Button>}
          <Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.saveCustomer()}>
            {t(cwShow?.customer ? "save" : "add")}</Button>
        </div>}>
        <div className={styles.form}>
          <Input label={t("field.name")} touch={touch} maxLength={200} value={s.form.name} onChange={(e) => s.setForm("name", e.target.value)} />
          <Input label={t("field.phone")} touch={touch} inputMode="tel" dir="ltr" maxLength={20} value={s.form.phone} onChange={(e) => s.setForm("phone", e.target.value)} />
          {!cwShow?.customer && <p className={styles.hint}>{t("field.phone_hint")}</p>}
          {cwShow?.customer && <Input label={t("field.note")} touch={touch} maxLength={500} value={s.form.note} onChange={(e) => s.setForm("note", e.target.value)} />}
          {cwShow?.customer && <Switch on={s.form.isActive} label={t("field.active")} touch={touch} data-help="customer-active" onChange={(on) => s.setForm("isActive", on)} />}
          {cwShow?.customer && <p className={styles.hint}>{t("field.active_hint")}</p>}
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>
      <Modal frozen={s.frozen} help={null} open={!!rm} onClose={s.close} tone="danger" icon={Trash2}
        title={rmShow ? t("remove_title", { name: rmShow.customer.name }) : ""} context={t("edit_title")} closeLabel={t("close")} origin={s.origin}
        back={{ label: t("edit_title"), onBack: s.backToEdit }}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="customer-remove-confirm" onClick={() => void s.removeCustomer()}>
          <Icon icon={Trash2} />{t("remove")}</Button>}>
        <div className={styles.form}>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("remove_warning")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>
      <Modal frozen={s.frozen} help={null} open={!!dw} onClose={s.close} title={t(dwShow?.kind === "write_off" ? "write_off_title" : "pay_title")} icon={dwShow?.kind === "write_off" ? Trash2 : HandCoins}
        tone={dwShow?.kind === "write_off" ? "danger" : "accent"} closeLabel={t("close")} origin={s.origin} wide
        context={dwShow ? `${dwShow.customer.name} · ${t("bill", { n: String(dwShow.debt.idBill) })}` : t("title")}
        footer={dwShow?.kind === "write_off"
          ? <Button variant="danger" touch={touch} loading={s.busy} disabled={!c} data-help="write-off-save" onClick={() => void s.saveDebt()}>
              <Icon icon={Trash2} />{t("write_off_save")}</Button>
          : <Button variant="primary" touch={touch} loading={s.busy} disabled={!c} data-help="pay-save" onClick={() => void s.saveDebt()}>
              <Icon icon={HandCoins} />{t("pay_save")}</Button>}>
        {/* the currencies could not be read: said, with Try again, never an empty window whose Pay does nothing */}
        {dwShow && !c && (s.moneyError
          ? <div className={styles.form} role="alert"><p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("money_failed")}</p>
              <p className={styles.hint}>{t(s.moneyError)}</p>
              {/* in a block of its own, so the column does not stretch it (a button is as wide as its words) */}
              {retryHelps(s.moneyError) && <div><Button touch={touch} data-help="obvious" onClick={() => s.retryMoney()}>{t("retry")}</Button></div>}</div>
          : <div className={styles.form}>{[0, 1, 2].map((i) => <Skeleton key={i} height={34} radius={10} />)}</div>)}
        {dwShow && c && (
          <div className={styles.payWrap}><div className={styles.payGrid}>
            <div className={styles.form}>
              <div className={styles.fact}><span>{t("owed")}</span><strong className="numeric">{money(dwShow.debt.owed, s.base, language)}</strong></div>
              {dwShow.kind === "pay"
                ? <Choice label={t("paid_by")} value={s.pay.method} data-help="pay-method" touch={touch} fill
                    options={METHODS.map((m) => ({ id: m.id, label: t(`method.${m.id}`), icon: m.icon }))} onPick={(v) => s.setPay("method", v)} />
                : <><Input label={t("write_off_reason")} touch={touch} maxLength={200} value={s.pay.note} onChange={(e) => s.setPay("note", e.target.value)} />
                    <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("write_off_warning")}</p></>}
              {/* beyond what is owed: cash gets the rest back as change (CHANGE GIVEN BACK RULE, 0258), in the currency chosen when
                  the business uses more than one (CHANGE CURRENCY RULE, 0278), drawn as on the Bill; a card or a transfer is
                  charged no more than is owed */}
              {dwShow.kind === "pay" && <Reveal show={s.change > 0 && s.changeCurrencies.length > 1} gap={0}>
                <Choice label={t("change_in")} value={s.changeCur?.id ?? s.base?.id ?? 0} data-help="pay-change-currency" touch={touch} fill
                  options={s.changeCurrencies.map((x) => ({ id: x.id, label: x.code }))} onPick={s.setChangeCurrency} />
              </Reveal>}
              {dwShow.kind === "pay" && <SmoothHeight>
                {s.change > 0 ? <p className={styles.change}><Icon icon={HandCoins} size={18} />{t("pay_change", { n: money(s.change, s.changeCur ?? s.base, language) })}</p>
                  : s.extra > 0 ? <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("pay_exact_only", { n: money(dwShow.debt.owed, s.base, language) })}</p>
                  : !c.isBase ? <p className={styles.hint}>{t("other_currency")}</p> : null}
              </SmoothHeight>}
              <Problem t={t} code={s.problem} />
            </div>
            <AmountPad value={s.pay.amount} onChange={(v) => s.setPay("amount", v)} label={t("amount")} currency={c.code}
              eraseLabel={t("erase")} touch={touch} currencyLabel={t("currency")}
              {...(dwShow.kind === "pay" ? { currencies: s.currencies, currencyId: s.pay.idCurrency, onCurrency: (id: number) => s.setPay("idCurrency", id) } : {})} />
          </div></div>
        )}
      </Modal>
    </>
  );
}
