// apps/staff/app/(shared)/customers/customers.sections.tsx — the Customers page's parts, the same in every layout: the
// filter tiles on the header band, the list with its search, the picked customer with what each bill still owes, and
// the windows (add or change a customer, take a debt payment, write off). Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { Banknote, CircleCheck, CreditCard, HandCoins, Landmark, NotebookPen, Pencil, Phone, Receipt, Search, Trash2,
  TriangleAlert, UserPlus, UserRound, Users } from "lucide-react";
import { AmountPad } from "@fasolya/ui/components/AmountPad";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { formatDateTime, formatMoney, formatNumber, type Language } from "@fasolya/ui/i18n";
import type { Currency } from "@fasolya/services/bills";
import { errorKey, type CustomersState } from "./customers.logic.ts";
import styles from "./customers.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: CustomersState; touch: boolean };
const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, c.decimals, language) : "");
// shortcut: dates in the device's time zone (the session does not carry the business's yet); upgrade when it does
const day = (d: Date, language: Language) => formatDateTime(d, language, Intl.DateTimeFormat().resolvedOptions().timeZone, { dateStyle: "medium" });

/** All and Owe money on the header band, each with its count. */
export function FilterStrip({ t, language, s }: Omit<P, "touch">) {
  const tiles = (["all", "owe"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="customers-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

function Problem({ t, code }: { t: T; code: string | null }) {
  return (
    <Reveal show={!!code} gap={12}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? t(errorKey(code)) : ""}</p>
    </Reveal>
  );
}

/** The customers, those who owe first, with a search by name or phone. */
export function CustomerList({ t, language, s, touch }: P) {
  if (s.loadError) return (
    <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
      <Button touch={touch} data-help="retry" onClick={s.retry}>{t("retry")}</Button></div>
  );
  return (
    <div className={styles.list}>
      <label className={styles.search}><Icon icon={Search} size={18} />
        <Input label={t("search")} touch={touch} value={s.search} onChange={(e) => s.setSearch(e.target.value)} /></label>
      {s.loading && [0, 1, 2, 3].map((i) => <Skeleton key={i} height={64} radius={18} />)}
      {!s.loading && s.shown.length === 0 && <div className={styles.empty}><Icon icon={Users} /><p>{t(s.search ? "empty.search" : `empty.${s.filter}`)}</p></div>}
      <AnimatePresence mode="popLayout" initial={false}>
        {s.shown.map((c, i) => (
          <ListRow key={c.id} index={i}>
            <button type="button" className={`${styles.row} ${s.picked === c.id ? styles.rowOn : ""} ${c.isActive ? "" : styles.off}`}
              data-help="customer" aria-pressed={s.picked === c.id} onClick={() => s.pick(c.id)}>
              <span className={styles.avatar}><Icon icon={UserRound} size={20} /></span>
              <span className={styles.rowText}>
                <span className={styles.name}>{c.name}</span>
                <span className={styles.meta} dir="ltr">{c.phone ?? t("no_phone")}</span>
              </span>
              {c.debt > 0
                ? <span className={`numeric ${styles.owes}`}>{money(c.debt, s.base, language)}</span>
                : <span className={styles.clear}><Icon icon={CircleCheck} size={16} />{t("clear")}</span>}
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

/** Add customer: under the list (the phone: in the bottom bar). */
export function AddCustomer({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <Button variant="primary" touch={touch} className={styles.grow} data-help="customer-add"
      onClick={(e) => s.open({ kind: "customer", customer: null }, e.currentTarget.getBoundingClientRect())}><Icon icon={UserPlus} />{t("add")}</Button>
  );
}

/** The picked customer: who they are, what they owe in all, and each bill they still owe on. */
export function CustomerDetail({ t, language, s, touch }: P) {
  const c = s.current;
  if (!c) return <div className={styles.empty}><Icon icon={UserRound} /><p>{t("pick")}</p></div>;
  return (
    <div className={styles.detail}>
      <div className={styles.head}>
        <span className={styles.bigAvatar}><Icon icon={UserRound} size={28} /></span>
        <span className={styles.rowText}>
          <span className={styles.bigName}>{c.name}</span>
          <span className={styles.meta}><Icon icon={Phone} size={14} /><span dir="ltr">{c.phone ?? t("no_phone")}</span></span>
          {c.note && <span className={styles.meta}><Icon icon={NotebookPen} size={14} />{c.note}</span>}
        </span>
        <Button touch={touch} data-help="customer-edit" onClick={(e) => s.open({ kind: "customer", customer: c }, e.currentTarget.getBoundingClientRect())}>
          <Icon icon={Pencil} />{t("edit")}</Button>
      </div>
      <div className={styles.total}>
        <span>{t("owes_total")}</span>
        <strong className="numeric">{money(c.debt, s.base, language)}</strong>
      </div>
      {s.debtsError && <div className={styles.empty} role="alert"><p>{t(s.debtsError)}</p>
        <Button touch={touch} data-help="retry" onClick={() => s.retryDebts()}>{t("retry")}</Button></div>}
      {!s.debtsError && s.debts === null && [0, 1].map((i) => <Skeleton key={i} height={92} radius={18} />)}
      {s.debts?.length === 0 && <div className={styles.empty}><Icon icon={CircleCheck} /><p>{t("empty.debts")}</p></div>}
      <AnimatePresence mode="popLayout" initial={false}>
        {s.debts?.map((d, i) => (
          <ListRow key={d.idBill} index={i}>
            <div className={styles.debt}>
              <span className={styles.debtIcon}><Icon icon={Receipt} size={18} /></span>
              <span className={styles.rowText}>
                <span className={styles.name}>{t("bill", { n: formatNumber(d.idBill, language) })}</span>
                <span className={styles.meta}>{t("since", { date: day(d.since, language) })}</span>
              </span>
              <strong className={`numeric ${styles.owes}`}>{money(d.owed, s.base, language)}</strong>
              <div className={styles.debtActions}>
                <Button touch={touch} variant="quietDanger" data-help="debt-write-off"
                  onClick={(e) => s.open({ kind: "write_off", debt: d }, e.currentTarget.getBoundingClientRect())}>{t("write_off")}</Button>
                <Button touch={touch} variant="primary" className={styles.grow} data-help="debt-pay"
                  onClick={(e) => s.open({ kind: "pay", debt: d }, e.currentTarget.getBoundingClientRect())}><Icon icon={HandCoins} />{t("take_payment")}</Button>
              </div>
            </div>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

const METHODS = [{ id: "cash" as const, icon: Banknote }, { id: "card" as const, icon: CreditCard }, { id: "transfer" as const, icon: Landmark }];

/** Every window of the page, placed once by each view. */
export function Windows({ t, language, s, touch }: P) {
  const w = s.win;
  const cw = w?.kind === "customer" ? w : null;
  const dw = w && w.kind !== "customer" ? w : null;
  const c = s.payCurrency;
  return (
    <>
      <Modal open={!!cw} onClose={s.close} title={t(cw?.customer ? "edit_title" : "add")} icon={cw?.customer ? Pencil : UserPlus} context={t("title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<div className={styles.actions}>
          {cw?.customer && <Button variant="quietDanger" touch={touch} data-help="customer-remove" disabled={s.busy} onClick={() => void s.saveCustomer(true)}>
            <Icon icon={Trash2} />{t("remove")}</Button>}
          <Button variant="primary" touch={touch} className={styles.grow} loading={s.busy} data-help="customer-save" onClick={() => void s.saveCustomer()}>
            {t(cw?.customer ? "save" : "add")}</Button>
        </div>}>
        <div className={styles.form}>
          <Input label={t("field.name")} touch={touch} maxLength={200} value={s.form.name} onChange={(e) => s.setForm("name", e.target.value)} />
          <Input label={t("field.phone")} touch={touch} inputMode="tel" dir="ltr" maxLength={20} value={s.form.phone} onChange={(e) => s.setForm("phone", e.target.value)} />
          {!cw?.customer && <p className={styles.hint}>{t("field.phone_hint")}</p>}
          {cw?.customer && <Input label={t("field.note")} touch={touch} maxLength={500} value={s.form.note} onChange={(e) => s.setForm("note", e.target.value)} />}
          {cw?.customer && <Switch on={s.form.isActive} label={t("field.active")} touch={touch} data-help="customer-active" onChange={(on) => s.setForm("isActive", on)} />}
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>
      <Modal open={!!dw} onClose={s.close} title={t(dw?.kind === "write_off" ? "write_off_title" : "pay_title")} icon={dw?.kind === "write_off" ? Trash2 : HandCoins}
        tone={dw?.kind === "write_off" ? "danger" : "accent"} closeLabel={t("close")} origin={s.origin} wide
        context={dw && s.current ? `${s.current.name} · ${t("bill", { n: formatNumber(dw.debt.idBill, language) })}` : t("title")}
        footer={dw?.kind === "write_off"
          ? <Button variant="danger" touch={touch} className={styles.grow} loading={s.busy} data-help="write-off-save" onClick={() => void s.saveDebt()}>
              <Icon icon={Trash2} />{t("write_off_save")}</Button>
          : <Button variant="primary" touch={touch} className={styles.grow} loading={s.busy} data-help="pay-save" onClick={() => void s.saveDebt()}>
              <Icon icon={HandCoins} />{t("pay_save")}</Button>}>
        {dw && c && (
          <div className={styles.payWrap}><div className={styles.payGrid}>
            <div className={styles.form}>
              <div className={styles.fact}><span>{t("owed")}</span><strong className="numeric">{money(dw.debt.owed, s.base, language)}</strong></div>
              {dw.kind === "pay"
                ? <Choice label={t("paid_by")} value={s.pay.method} data-help="pay-method" touch={touch} fill
                    options={METHODS.map((m) => ({ id: m.id, label: t(`method.${m.id}`), icon: m.icon }))} onPick={(v) => s.setPay("method", v)} />
                : <><Input label={t("write_off_reason")} touch={touch} maxLength={200} value={s.pay.note} onChange={(e) => s.setPay("note", e.target.value)} />
                    <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("write_off_warning")}</p></>}
              {dw.kind === "pay" && !c.isBase && <p className={styles.hint}>{t("other_currency")}</p>}
              <Problem t={t} code={s.problem} />
            </div>
            <AmountPad value={s.pay.amount} onChange={(v) => s.setPay("amount", v)} label={t("amount")} currency={c.code} decimals={c.decimals}
              eraseLabel={t("erase")} touch={touch} currencyLabel={t("currency")}
              {...(dw.kind === "pay" ? { currencies: s.currencies, currencyId: s.pay.idCurrency, onCurrency: (id: number) => s.setPay("idCurrency", id) } : {})} />
          </div></div>
        )}
      </Modal>
    </>
  );
}
