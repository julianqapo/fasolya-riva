// apps/staff/app/(shared)/suppliers/supplier/supplier.windows.tsx — a supplier's own page's windows (ADD AND CHANGE IN A
// WINDOW), each made for what it records: changing or removing the supplier (the one supplier window, suppliers.windows.tsx),
// a new invoice (its currency, its due day and the supplier's whole paper, supplier.lines.tsx), the invoice's due day, more
// of the paper's lines (Receive stock), the camera that reads a barcode, money on an invoice (payment, refund or write-off, paid by, the pad),
// cancelling a money row, the invoice's discount, and one line of the invoice: its window (what was bought, its total, what is in
// stock, its expiry) with Correct (the right quantity, expiry date and the paper's total on the pad), Return (how many went back to the supplier) and
// Delete (a line saved by mistake), each with Back to it, and cancelling a return (owner, 2026-12-19). Props in, callbacks out.
import { BadgePercent, Ban, Banknote, CalendarClock, CreditCard, FilePlus2, HandCoins, Landmark, Package, PackagePlus, Pencil, Trash2, TriangleAlert,
  Undo2 } from "lucide-react";
import type { MouseEvent } from "react";
import { AmountPad } from "@fasolya/ui/components/AmountPad";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { SmoothHeight } from "@fasolya/ui/components/Reveal";
import { amountText, formatNumber } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import { retryHelps } from "@fasolya/services/errors";
import { errorKey } from "./supplier.logic.ts";
import { PaperLines, ScanCode } from "./supplier.lines.tsx";
import { dayOf, money, type P, type T } from "./supplier.sections.tsx";
import { Problem as Refusal, SupplierWindow } from "../suppliers.windows.tsx";
import styles from "./supplier.module.css";

const METHODS = [{ id: "cash" as const, icon: Banknote }, { id: "card" as const, icon: CreditCard }, { id: "transfer" as const, icon: Landmark }];

/** The refusal's words, as the supplier window says them. */
const Problem = ({ t, code }: { t: T; code: string | null }) => <Refusal t={t} code={code} errorKey={errorKey} />;
/** A line's refusal: OVERPAY there means the invoice is already paid above what it would come to (INVOICE PAID ABOVE TOTAL
 *  RULE), not a payment too big, so it has its own words. */
const lineKey = (c: string) => (c === "OVERPAY" ? "error.OVERPAY_line" : errorKey(c));
const LineProblem = ({ t, code }: { t: T; code: string | null }) => <Refusal t={t} code={code} errorKey={lineKey} />;

/** `compact`: the phone, where the pay window keeps its pad narrow. */
export function SupplierWindows(p: P & { compact?: boolean }) {
  const { t, language, s, touch, compact = false } = p;
  const w = s.win;
  const inv = s.inv;
  const lineProps = { t, language, touch, paper: s.paper, products: s.products, productsFailed: s.productsFailed,
    retryProducts: () => s.loadProducts(), sections: s.sections, sectionsError: s.sectionsError };
  const where = s.current ? (inv ? `${s.current.name} · ${t("invoice", { n: formatNumber(inv.number, language) })}` : s.current.name) : t("title");
  // the line a line window was opened for, as the invoice shows it now (winLine), with its unit and how many: 2, 2.5, 0.125
  const L = useLast(s.winLine);
  const moneyWin = useLast(w?.kind === "money" ? w : null);
  const retWin = useLast(w?.kind === "return" ? w : null);
  const n = (x: number) => formatNumber(x, language, Number.isInteger(x) ? 0 : 3);
  const unit = L?.unit ? t(`unit.${L.unit}`) : "";
  const withUnit = (x: number) => (unit ? `${n(x)} ${unit}` : n(x));
  const lineName = L ? pickText(L.name, language) : "";
  // a line's own windows name it in their second line, which wraps; Back says only "Line", since a long product name there
  // was cut ("White sugar, 50 kg sacks from…", 2026-12-19)
  const lineWhere = L ? `${where} · ${lineName}` : where;
  const toLine = { label: t("line_back"), onBack: s.backToLine };
  const fact = (label: string, value: string) => <div className={styles.fact}><span>{label}</span><strong className="numeric">{value}</strong></div>;
  const lineOpen = (kind: "line-correct" | "line-return" | "line-delete") => (e: MouseEvent<HTMLButtonElement>) => {
    if (L) s.open({ kind, batch: L }, e.currentTarget.getBoundingClientRect());
  };
  return (
    <>
      {/* the supplier: changed or removed */}
      <SupplierWindow t={t} w={s.supplierWin} touch={touch} context={s.current?.name ?? t("title")} />

      {/* a new invoice: its currency, due day and every line of the supplier's paper, saved in one go (INVOICE LINES RULE) */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "invoice"} onClose={s.close} title={t("new_invoice")} icon={FilePlus2} context={s.current?.name ?? t("title")}
        closeLabel={t("close")} origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} disabled={!s.base} data-help="invoice-save" onClick={() => void s.saveInvoice()}>
          <Icon icon={FilePlus2} />{t("save_invoice")}</Button>}>
        <div className={styles.form}>
          <div className={styles.paperTop}>
            {/* one currency: nothing to choose, so it is only said (owner, 2026-12-07) */}
            {s.currencies.length > 1
              ? <Choice label={t("invoice_currency")} value={s.idCurrency || s.base?.id || 0} data-help="invoice-currency" touch={touch}
                  options={s.currencies.map((c) => ({ id: c.id, label: c.code }))} onPick={s.setIdCurrency} />
              : s.currenciesError && !s.base
                ? <p className={styles.hint} role="alert">{t(s.currenciesError)} {retryHelps(s.currenciesError) && <Button touch={touch} data-help="obvious" onClick={s.retryCurrencies}>{t("retry")}</Button>}</p>
                : <p className={styles.hint}>{t("invoice_in", { code: s.currencies[0]?.code ?? s.base?.code ?? "" })}</p>}
            <Input label={t("due_field")} touch={touch} type="date" dir="ltr" value={s.newDue} onChange={(e) => s.setNewDue(e.target.value)} />
          </div>
          <PaperLines {...lineProps} currency={s.currencies.find((c) => c.id === (s.idCurrency || s.base?.id))?.code ?? s.base?.code ?? ""} />
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      {/* the invoice's due day: the day the supplier wants their money; empty, it is never overdue */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "due"} onClose={s.close} title={t("due_title")} icon={CalendarClock} context={where} closeLabel={t("close")}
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

      {/* more of the paper's lines on the open invoice, saved in one go */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "receive"} onClose={s.close} title={t("receive")} icon={PackagePlus} context={where} closeLabel={t("close")}
        origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="receive-save" onClick={() => void s.saveReceive()}>
          <Icon icon={PackagePlus} />{t("receive_save")}</Button>}>
        {inv && (
          <div className={styles.form}>
            <PaperLines {...lineProps} currency={inv.currency.code} />
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>
      <ScanCode t={t} touch={touch} paper={s.paper} context={w?.kind === "invoice" ? t("new_invoice") : t("receive")} />

      {/* money on the invoice */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "pay"} onClose={s.close} title={t("pay")} icon={HandCoins} context={where} closeLabel={t("close")} origin={s.origin} wide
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
      <Modal frozen={s.frozen} help={null} open={w?.kind === "money"} onClose={s.close} title={moneyWin ? t(`type.${moneyWin.money.type}`) : ""} icon={Ban} tone="danger"
        context={where} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="money-cancel" onClick={() => void s.cancelMoney()}>
          <Icon icon={Ban} />{t("cancel_money")}</Button>}>
        {moneyWin && (
          <div className={styles.form}>
            <div className={styles.fact}><span>{t("amount")}</span><strong className="numeric">{money(moneyWin.money.amount, moneyWin.money.currency, language)}</strong></div>
            <Input label={t("reason")} touch={touch} maxLength={200} value={s.pay.note} onChange={(e) => s.setPay("note", e.target.value)} />
            <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("cancel_warning")}</p>
            <Problem t={t} code={s.problem} />
          </div>
        )}
      </Modal>

      {/* one line of the invoice: what was bought, its total and what is in stock; Correct, Return or Delete it */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "line"} onClose={s.close} title={lineName} icon={Package} context={where} closeLabel={t("close")} origin={s.origin}
        footer={<div className={styles.actions}>
          {/* faded once anything ever left it: the database refuses it then (BATCH_HAS_MOVEMENTS), and the line below says why */}
          <Button variant="quietDanger" touch={touch} data-help="line-delete" disabled={!L || L.used} onClick={lineOpen("line-delete")}>
            <Icon icon={Trash2} />{t("line_delete")}</Button>
          <Button touch={touch} data-help="line-correct" disabled={!L} onClick={lineOpen("line-correct")}><Icon icon={Pencil} />{t("line_correct")}</Button>
          <Button variant="primary" touch={touch} data-help="line-return" disabled={!L || L.left <= 0} onClick={lineOpen("line-return")}>
            <Icon icon={Undo2} flip />{t("line_return")}</Button>
        </div>}>
        {L && inv && (
          <div className={styles.form}>
            <div className={styles.lineFacts}>
              {fact(t("line_bought"), withUnit(L.quantity))}
              {fact(t("total"), L.totalCost === null ? "—" : money(L.totalCost, inv.currency, language))}
              {fact(t("line_in_stock"), withUnit(L.left))}
              {fact(t("line_expiry"), L.expiry ? dayOf(L.expiry, language) : "—")}
            </div>
            {L.used && <p className={styles.hint}>{t("line_used")}</p>}
          </div>
        )}
      </Modal>

      {/* correct the line: the right quantity, expiry date and the paper's total for it (BATCH TOTAL RULE) */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "line-correct"} onClose={s.close} back={toLine} title={t("line_correct_title")} icon={Pencil}
        context={lineWhere} closeLabel={t("close")} origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="line-correct-save" onClick={() => void s.saveLineCorrect()}>{t("save")}</Button>}>
        {L && inv && (
          <div className={styles.wrap}><div className={styles.grid2}>
            <div className={styles.form}>
              <Input label={t("right_quantity", { unit })} touch={touch} inputMode="decimal" dir="ltr" value={s.lineForm.quantity}
                onChange={(e) => s.setLineForm("quantity", e.target.value)} />
              <Input label={t("expiry")} touch={touch} type="date" dir="ltr" value={s.lineForm.expiry}
                onChange={(e) => s.setLineForm("expiry", e.target.value)} />
              <Input label={t("reason")} touch={touch} maxLength={200} value={s.lineForm.note} onChange={(e) => s.setLineForm("note", e.target.value)} />
              <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("correct_warning")}</p>
              <LineProblem t={t} code={s.problem} />
            </div>
            <AmountPad value={s.lineForm.total} onChange={(v) => s.setLineForm("total", v)} label={t("paper_total")} currency={inv.currency.code}
              eraseLabel={t("erase")} touch={touch} />
          </div></div>
        )}
      </Modal>

      {/* return some of the line to the supplier: the invoice goes down by what they cost */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "line-return"} onClose={s.close} back={toLine} title={t("line_return_title")} icon={Undo2}
        context={lineWhere} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="line-return-save" onClick={() => void s.saveLineReturn()}>
          <Icon icon={Undo2} flip />{t("line_return_save")}</Button>}>
        {L && (
          <div className={styles.form}>
            {fact(t("line_in_stock"), withUnit(L.left))}
            <p className={styles.hint}>{t("line_return_hint")}</p>
            <div className={styles.pair}>
              <Input label={t("quantity", { unit })} touch={touch} inputMode="decimal" dir="ltr" value={s.lineForm.quantity}
                onChange={(e) => s.setLineForm("quantity", e.target.value)} />
              <Input label={t("note")} touch={touch} maxLength={200} value={s.lineForm.note} onChange={(e) => s.setLineForm("note", e.target.value)} />
            </div>
            <LineProblem t={t} code={s.problem} />
          </div>
        )}
      </Modal>

      {/* delete a line saved by mistake (nothing ever left it): its stock and the invoice go down */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "line-delete"} onClose={s.close} back={toLine} title={t("line_delete_title")} icon={Trash2} tone="danger"
        context={lineWhere} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="line-delete-confirm" onClick={() => void s.removeLine()}>
          <Icon icon={Trash2} />{t("line_delete")}</Button>}>
        {L && <div className={styles.form}>
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("line_delete_warning", { n: n(L.quantity), unit })}</p>
          <LineProblem t={t} code={s.problem} /></div>}
      </Modal>

      {/* cancel a return: the units come back into stock and onto the invoice */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "return"} onClose={s.close} title={t("returned_title")} icon={Ban} tone="danger"
        context={lineWhere} closeLabel={t("close")} origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="line-return-cancel" onClick={() => void s.cancelReturn()}>
          <Icon icon={Ban} />{t("cancel_return")}</Button>}>
        {retWin && (
          <div className={styles.form}>
            {fact(t("line_returned"), withUnit(retWin.ret.quantity))}
            <Input label={t("reason")} touch={touch} maxLength={200} value={s.lineForm.note} onChange={(e) => s.setLineForm("note", e.target.value)} />
            <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("return_cancel_warning")}</p>
            <LineProblem t={t} code={s.problem} />
          </div>
        )}
      </Modal>

      {/* the invoice's discount */}
      <Modal frozen={s.frozen} help={null} open={w?.kind === "discount"} onClose={s.close} title={t("discount")} icon={BadgePercent} context={where} closeLabel={t("close")} origin={s.origin}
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
