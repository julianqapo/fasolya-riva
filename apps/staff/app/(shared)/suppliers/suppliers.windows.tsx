// apps/staff/app/(shared)/suppliers/suppliers.windows.tsx — the Suppliers page's windows (ADD AND CHANGE IN A WINDOW),
// each made for what it records: a supplier (name, email, active, remove), a new invoice (its currency), receiving stock
// (the products to pick from beside how many and the paper's total on a number pad), money on an invoice (payment,
// refund or write-off, paid by, the pad), cancelling a money row, and the invoice's discount. Props in, callbacks out.
import { BadgePercent, Ban, Banknote, CreditCard, FilePlus2, HandCoins, Landmark, PackagePlus, Pencil, Search, Trash2, TriangleAlert, Truck,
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
import { Switch } from "@fasolya/ui/components/Switch";
import { amountText, formatNumber } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import { errorKey } from "./suppliers.logic.ts";
import { money, type P, type T } from "./suppliers.sections.tsx";
import styles from "./suppliers.module.css";
import { suppliersWindows } from "./suppliers.help.ts";

const METHODS = [{ id: "cash" as const, icon: Banknote }, { id: "card" as const, icon: CreditCard }, { id: "transfer" as const, icon: Landmark }];

/** The refusal's words. `amount`: what is open with the supplier, when this login sees money; a Remove refused for money
 *  owed then says how much (REMOVED SUPPLIER RULE), else the same words without it, never a blank. */
function Problem({ t, code, amount }: { t: T; code: string | null; amount?: string }) {
  const withAmount = !!amount && (code === "SUPPLIER_OWED" || code === "SUPPLIER_OWES_US");
  return (
    <Reveal show={!!code} gap={12}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? (withAmount ? t(`error.${code}_amount`, { amount }) : t(errorKey(code))) : ""}</p>
    </Reveal>
  );
}

/** `compact`: the phone, where the products are a dropdown instead of a list, so the whole sheet fits. */
export function SuppliersWindows(p: P & { compact?: boolean }) {
  const { t, language, s, touch, compact = false } = p;
  const w = s.win;
  const sw = w?.kind === "supplier" ? w : null;
  const inv = s.inv;
  const where = s.current ? (inv ? `${s.current.name} · ${t("invoice", { n: formatNumber(inv.number, language) })}` : s.current.name) : t("title");
  // Opened over the invoice's own window (CLEAR HEADERS: a window from a window has Back), Back returns to that invoice.
  const toInvoice = s.pickedInvoice !== null && inv ? { label: t("invoice", { n: formatNumber(inv.number, language) }), onBack: s.close } : undefined;
  return (
    <>
      {/* a supplier */}
      <Modal help={{ of: suppliersWindows.windows.supplier, t }} open={!!sw} onClose={s.close} title={t(sw?.supplier ? "edit_supplier" : "add_supplier")} icon={sw?.supplier ? Pencil : Truck}
        context={t("title")} closeLabel={t("close")} origin={s.origin}
        footer={<div className={styles.actions}>
          {sw?.supplier && <Button variant="quietDanger" touch={touch} data-help="supplier-remove" disabled={s.busy} onClick={() => void s.saveSupplier(true)}>
            <Icon icon={Trash2} />{t("remove")}</Button>}
          <Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.saveSupplier()}>
            {t(sw?.supplier ? "save" : "add_supplier")}</Button>
        </div>}>
        <div className={styles.form}>
          <Input label={t("field.name")} touch={touch} maxLength={200} value={s.supplierForm.name} onChange={(e) => s.setSupplierForm("name", e.target.value)} />
          <Input label={t("field.email")} touch={touch} type="email" dir="ltr" maxLength={320} value={s.supplierForm.email}
            onChange={(e) => s.setSupplierForm("email", e.target.value)} />
          {sw?.supplier && <Switch on={s.supplierForm.isActive} label={t("field.active")} touch={touch} data-help="supplier-active"
            onChange={(on) => s.setSupplierForm("isActive", on)} />}
          {sw?.supplier && <p className={styles.hint}>{t("field.active_hint")}</p>}
          <Problem t={t} code={s.problem}
            amount={sw?.supplier && s.moneySeen && s.current?.id === sw.supplier.id
              // only when the total points the same way as the refusal: owed in one currency and owing in another can cancel out
              && (s.problem === "SUPPLIER_OWED" ? s.current.due > 0 : s.current.due < 0) ? money(Math.abs(s.current.due), s.base, language) || undefined : undefined} />
        </div>
      </Modal>

      {/* a new invoice */}
      <Modal help={{ of: suppliersWindows.windows.new_invoice, t }} open={w?.kind === "invoice"} onClose={s.close} title={t("new_invoice")} icon={FilePlus2} context={s.current?.name ?? t("title")}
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
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      {/* receive stock */}
      <Modal help={{ of: suppliersWindows.windows.receive, t }} open={w?.kind === "receive"} onClose={s.close} title={t("receive")} icon={PackagePlus} context={where} back={toInvoice} closeLabel={t("close")}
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
      <Modal help={{ of: suppliersWindows.windows.pay, t }} open={w?.kind === "pay"} onClose={s.close} title={t("pay")} icon={HandCoins} context={where} back={toInvoice} closeLabel={t("close")} origin={s.origin} wide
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
      <Modal help={{ of: suppliersWindows.windows.money, t }} open={w?.kind === "money"} onClose={s.close} title={w?.kind === "money" ? t(`type.${w.money.type}`) : ""} icon={Ban} tone="danger"
        context={where} back={toInvoice} closeLabel={t("close")} origin={s.origin}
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
      <Modal help={{ of: suppliersWindows.windows.discount, t }} open={w?.kind === "discount"} onClose={s.close} title={t("discount")} icon={BadgePercent} context={where} back={toInvoice} closeLabel={t("close")} origin={s.origin}
        footer={<div className={styles.actions}>
          {s.detail?.discount && <Button variant="quietDanger" touch={touch} data-help="discount-remove" disabled={s.busy} onClick={() => void s.removeDiscount()}>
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
