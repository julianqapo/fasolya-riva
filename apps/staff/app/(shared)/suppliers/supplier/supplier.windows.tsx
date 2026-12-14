// apps/staff/app/(shared)/suppliers/supplier/supplier.windows.tsx — a supplier's own page's windows (ADD AND CHANGE IN A
// WINDOW), each made for what it records: changing or removing the supplier (the one supplier window, suppliers.windows.tsx),
// a new invoice (its currency and its due day), the invoice's due day, receiving stock (the products to pick from beside how
// many and the paper's total on a number pad), money on an invoice (payment, refund or write-off, paid by, the pad),
// cancelling a money row, and the invoice's discount. Props in, callbacks out.
import { BadgePercent, Ban, Banknote, CalendarClock, CreditCard, FilePlus2, HandCoins, Landmark, PackagePlus, Search, Trash2, TriangleAlert,
  Undo2 } from "lucide-react";
import { AmountPad } from "@fasolya/ui/components/AmountPad";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal, SmoothHeight } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Select } from "@fasolya/ui/components/Select";
import { amountText, formatNumber } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import { errorKey } from "./supplier.logic.ts";
import { money, type P, type T } from "./supplier.sections.tsx";
import { Problem as Refusal, SupplierWindow } from "../suppliers.windows.tsx";
import styles from "./supplier.module.css";

const METHODS = [{ id: "cash" as const, icon: Banknote }, { id: "card" as const, icon: CreditCard }, { id: "transfer" as const, icon: Landmark }];

/** The refusal's words, as the supplier window says them. */
const Problem = ({ t, code }: { t: T; code: string | null }) => <Refusal t={t} code={code} errorKey={errorKey} />;

/** `compact`: the phone, where the products are a dropdown instead of a list, so the whole sheet fits. */
export function SupplierWindows(p: P & { compact?: boolean }) {
  const { t, language, s, touch, compact = false } = p;
  const w = s.win;
  const inv = s.inv;
  const where = s.current ? (inv ? `${s.current.name} · ${t("invoice", { n: formatNumber(inv.number, language) })}` : s.current.name) : t("title");
  return (
    <>
      {/* the supplier: changed or removed */}
      <SupplierWindow t={t} w={s.supplierWin} touch={touch} context={s.current?.name ?? t("title")} />

      {/* a new invoice */}
      <Modal help={null} open={w?.kind === "invoice"} onClose={s.close} title={t("new_invoice")} icon={FilePlus2} context={s.current?.name ?? t("title")}
        closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="invoice-save" onClick={() => void s.saveInvoice()}>
          <Icon icon={FilePlus2} />{t("open_invoice")}</Button>}>
        <div className={styles.form}>
          {/* one currency: nothing to choose, so it is only said (owner, 2026-12-07) */}
          {s.currencies.length > 1
            ? <><Choice label={t("invoice_currency")} value={s.idCurrency} data-help="invoice-currency" touch={touch} fill
                options={s.currencies.map((c) => ({ id: c.id, label: c.code }))} onPick={s.setIdCurrency} />
              <p className={styles.hint}>{t("invoice_currency_hint")}</p></>
            : <p className={styles.hint}>{t("invoice_in", { code: s.currencies[0]?.code ?? "" })}</p>}
          <Input label={t("due_field")} touch={touch} type="date" dir="ltr" value={s.newDue} onChange={(e) => s.setNewDue(e.target.value)} />
          <p className={styles.hint}>{t("due_field_hint")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      {/* the invoice's due day: the day the supplier wants their money; empty, it is never overdue */}
      <Modal help={null} open={w?.kind === "due"} onClose={s.close} title={t("due_title")} icon={CalendarClock} context={where} closeLabel={t("close")}
        origin={s.origin}
        footer={<div className={styles.actions}>
          {inv?.dueDate && <Button variant="quietDanger" touch={touch} data-help="due-clear" disabled={s.busy} onClick={() => s.saveDue(true)}>
            <Icon icon={Trash2} />{t("due_clear")}</Button>}
          <Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.saveDue()}>{t("save")}</Button>
        </div>}>
        <div className={styles.form}>
          <Input label={t("due_field")} touch={touch} type="date" dir="ltr" value={s.due} onChange={(e) => s.setDue(e.target.value)} />
          <p className={styles.hint}>{t("due_field_hint")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      {/* receive stock */}
      <Modal help={null} open={w?.kind === "receive"} onClose={s.close} title={t("receive")} icon={PackagePlus} context={where} closeLabel={t("close")}
        origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="receive-save" onClick={() => void s.saveReceive()}>
          <Icon icon={PackagePlus} />{t("receive_save")}</Button>}>
        {inv && (
          <div className={styles.wrap}><div className={styles.grid2}>
            {compact
              ? <Select label={t("product")} touch={touch} value={s.receive.idProduct ? String(s.receive.idProduct) : ""} placeholder={t("choose")}
                  options={(s.products ?? []).map((x) => ({ value: String(x.id), label: pickText(x.name, language) }))}
                  onChange={(e) => s.setReceive("idProduct", Number(e.target.value))} />
              : <div className={styles.form}>
                  <label className={styles.search}><Icon icon={Search} size={18} />
                    <Input label={t("search_product")} touch={touch} value={s.productSearch} onChange={(e) => s.setProductSearch(e.target.value)} /></label>
                  <div className={styles.pickList}>
                    {s.products === null && !s.productsFailed && [0, 1, 2].map((i) => <Skeleton key={i} height={48} radius={14} />)}
                    {s.products?.length === 0 && <p className={styles.hint}>{t("empty.products")}</p>}
                    {s.shownProducts.map((x) => (
                      <button key={x.id} type="button" data-help="receive-product" aria-pressed={s.receive.idProduct === x.id}
                        className={`${styles.pick} ${s.receive.idProduct === x.id ? styles.pickOn : ""}`} onClick={() => s.setReceive("idProduct", x.id)}>
                        <span className={styles.name}>{pickText(x.name, language)}</span><span className={styles.meta}>{t(`unit.${x.unit}`)}</span></button>
                    ))}
                  </div>
                </div>}
            <div className={styles.form}>
              <div className={styles.pair}>
                <Input label={t("quantity", { unit: t(`unit.${s.products?.find((x) => x.id === s.receive.idProduct)?.unit ?? "piece"}`) })} touch={touch}
                  inputMode="decimal" dir="ltr" value={s.receive.quantity} onChange={(e) => s.setReceive("quantity", e.target.value)} />
                <Input label={t("expiry")} touch={touch} type="date" dir="ltr" value={s.receive.expiry} onChange={(e) => s.setReceive("expiry", e.target.value)} />
              </div>
              <AmountPad value={s.receive.total} onChange={(v) => s.setReceive("total", v)} label={t("paper_total")} currency={inv.currency.code}
                eraseLabel={t("erase")} touch={touch} />
              <Problem t={t} code={s.problem} />
              {/* the list of products could not be loaded: nothing can be received without it, so it is asked again here */}
              <Reveal show={s.productsFailed}>
                <Button touch={touch} data-help="obvious" onClick={() => s.loadProducts()}>{t("retry")}</Button>
              </Reveal>
            </div>
          </div></div>
        )}
      </Modal>

      {/* money on the invoice */}
      <Modal help={null} open={w?.kind === "pay"} onClose={s.close} title={t("pay")} icon={HandCoins} context={where} closeLabel={t("close")} origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="pay-save" onClick={() => void s.savePay()}>
          <Icon icon={HandCoins} />{t(`save.${s.pay.type}`)}</Button>}>
        {inv && s.payCurrency && (
          <div className={styles.wrap}><div className={styles.grid2}>
            <div className={styles.form}>
              <Choice label={t("kind")} value={s.pay.type} data-help="pay-type" touch={touch} fill hideLabel={compact} onPick={(v) => s.setPay("type", v)}
                options={[{ id: "payment", label: t("type.payment"), icon: HandCoins }, { id: "refund", label: t("type.refund"), icon: Undo2 },
                  { id: "write_off", label: t("type.write_off"), icon: Ban }]} />
              <SmoothHeight>
                {s.pay.type === "write_off"
                  ? <p className={styles.hint}>{t("write_off_hint")}</p>
                  : <Choice label={t("paid_by")} value={s.pay.method} data-help="pay-method" touch={touch} fill onPick={(v) => s.setPay("method", v)}
                      options={METHODS.map((m) => ({ id: m.id, label: t(`method.${m.id}`), icon: m.icon }))} />}
              </SmoothHeight>
              <Input label={t("note")} touch={touch} maxLength={200} value={s.pay.note} onChange={(e) => s.setPay("note", e.target.value)} />
              <Problem t={t} code={s.problem} />
            </div>
            <AmountPad value={s.pay.amount} onChange={(v) => s.setPay("amount", v)} label={t("amount")} currency={s.payCurrency.code}
              eraseLabel={t("erase")} touch={touch} currencies={s.currencies} currencyId={s.pay.idCurrency}
              onCurrency={(id) => s.setPay("idCurrency", id)} currencyLabel={t("currency")}>
              {s.left > 0 && s.pay.idCurrency === inv.currency.id && <button type="button" className={styles.exact} data-help="pay-left"
                onClick={() => s.setPay("amount", amountText(s.left))}>{t("exact", { n: money(s.left, inv.currency, language) })}</button>}
            </AmountPad>
          </div></div>
        )}
      </Modal>

      {/* cancel a money row */}
      <Modal help={null} open={w?.kind === "money"} onClose={s.close} title={w?.kind === "money" ? t(`type.${w.money.type}`) : ""} icon={Ban} tone="danger"
        context={where} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="money-cancel" onClick={() => void s.cancelMoney()}>
          <Icon icon={Ban} />{t("cancel_money")}</Button>}>
        {w?.kind === "money" && (
          <div className={styles.form}>
            <div className={styles.fact}><span>{t("amount")}</span><strong className="numeric">{money(w.money.amount, w.money.currency, language)}</strong></div>
            <Input label={t("reason")} touch={touch} maxLength={200} value={s.pay.note} onChange={(e) => s.setPay("note", e.target.value)} />
            <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("cancel_warning")}</p>
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>

      {/* the invoice's discount */}
      <Modal help={null} open={w?.kind === "discount"} onClose={s.close} title={t("discount")} icon={BadgePercent} context={where} closeLabel={t("close")} origin={s.origin}
        footer={<div className={styles.actions}>
          {s.detail?.discount && <Button variant="quietDanger" touch={touch} data-help="discount-remove" disabled={s.busy} onClick={() => s.removeDiscount()}>
            <Icon icon={Trash2} />{t("remove")}</Button>}
          <Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.saveDiscount()}>{t("save")}</Button>
        </div>}>
        {inv && (
          <div className={styles.form}>
            <Choice label={t("kind")} value={s.discount.type} data-help="discount-type" touch={touch} fill onPick={(v) => s.setDiscountForm("type", v)}
              options={[{ id: "percent", label: t("percent") }, { id: "amount", label: t("amount") }]} />
            {s.discount.type === "percent"
              ? <Input label={t("percent_value")} touch={touch} inputMode="decimal" dir="ltr" value={s.discount.value} onChange={(e) => s.setDiscountForm("value", e.target.value)} />
              : <AmountPad value={s.discount.value} onChange={(v) => s.setDiscountForm("value", v)} label={t("amount_off")} currency={inv.currency.code}
                  eraseLabel={t("erase")} touch={touch} />}
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>
    </>
  );
}
