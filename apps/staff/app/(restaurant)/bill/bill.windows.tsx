// apps/staff/app/(restaurant)/bill/bill.windows.tsx — the Bill page's windows (ADD AND CHANGE IN A WINDOW), each made for
// what it records: the dish picker (sections, dishes as cards, the order with its total and Send), one item (cancel:
// put back or wasted), the discount (percent or amount, the new total in view), a payment (currency, method, a number
// pad, the change), one money row (cancel it), and closing the bill. Props in, callbacks out; no data access.
import { Banknote, BadgePercent, Ban, CreditCard, HandCoins, Landmark, Lock, Minus, PackageX, Plus, Receipt, Search, Send,
  ShoppingBasket, Trash2, TriangleAlert, Undo2, UserPlus, Users } from "lucide-react";
import type { ReactNode } from "react";
import { AmountPad } from "@fasolya/ui/components/AmountPad";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal, SmoothHeight } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { amountText, formatNumber } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import type { PaymentMethod } from "@fasolya/services/bills";
import { errorKey } from "./bill.logic.ts";
import { billTitle, money, moneyType, type P } from "./bill.sections.tsx";
import styles from "./bill.module.css";

const METHODS: { id: PaymentMethod; icon: typeof Banknote }[] = [
  { id: "cash", icon: Banknote }, { id: "card", icon: CreditCard }, { id: "transfer", icon: Landmark }];

function Problem({ t, s }: Pick<P, "t" | "s">) {
  return (
    <Reveal show={!!s.problem} gap={12}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.problem ? t(errorKey(s.problem)) : ""}</p>
    </Reveal>
  );
}

// ── the dish picker ──────────────────────────────────────────────────────────────────────────────────────────────────
export function AddWindow({ t, language, s, touch }: P) {
  const m = s.menu;
  const cur = m ? { id: 0, code: m.currency.code, symbol: "", decimals: m.currency.decimals, isBase: true } : s.base;
  const count = (id: number) => s.cart.find((l) => l.idProduct === id)?.quantity ?? 0;
  const items = s.cart.reduce((n, l) => n + l.quantity, 0);
  return (
    <Modal open={s.win?.kind === "add"} onClose={s.close} title={t("items.add")} icon={ShoppingBasket} context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin} wide
      footer={<div className={styles.actions}>
        <span className={styles.footTotal}><span>{t("items.count", { n: formatNumber(items, language) })}</span>
          <strong className="numeric">{money(s.cartTotal, cur, language)}</strong></span>
        <Button variant="primary" touch={touch} className={styles.grow} data-help="send" loading={s.busy} disabled={items === 0}
          onClick={() => void s.send()}><Icon icon={Send} />{t("send")}</Button>
      </div>}>
      <div className={styles.picker}><div className={styles.pickerGrid}>
        <div className={styles.pickerMenu}>
          {s.menuError ? <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{t(s.menuError)}</p> : !m
            ? <div className={styles.dishes}>{[0, 1, 2, 3, 4, 5].map((i) => <Skeleton key={i} height={92} radius={18} />)}</div>
            : <>
              <label className={styles.search}><Icon icon={Search} size={18} />
                <Input label={t("search")} touch={touch} value={s.search} onChange={(e) => s.setSearch(e.target.value)} /></label>
              <div className={styles.sections}>
                {[{ id: null as number | null, name: t("sections.all") }, ...m.sections.map((x) => ({ id: x.id as number | null, name: pickText(x.name, language) }))]
                  .map((x) => (
                    <button key={x.id ?? "all"} type="button" data-help="picker-section" aria-pressed={s.section === x.id}
                      className={`${styles.choice} ${s.section === x.id ? styles.choiceOn : ""}`} onClick={() => s.setSection(x.id)}>{x.name}</button>
                  ))}
              </div>
              {s.products.length === 0 && <p className={styles.hint}>{t("empty.dishes")}</p>}
              <div className={styles.dishes}>
                {s.products.map((p) => {
                  const n = count(p.id);
                  return (
                    <button key={p.id} type="button" data-help="picker-dish" className={`${styles.dish} ${n ? styles.dishOn : ""}`}
                      onClick={() => s.addToCart(p.id)}>
                      <span className={styles.dishName}>{pickText(p.name, language)}</span>
                      <span className={`numeric ${styles.dishPrice}`}>{money(p.price ?? 0, cur, language)}</span>
                      {n > 0 && <span className={`numeric ${styles.dishCount}`}>{formatNumber(n, language)}</span>}
                    </button>
                  );
                })}
              </div>
            </>}
        </div>
        <div className={styles.cart}>
          <span className={styles.fieldLabel}>{t("items.order")}</span>
          {s.cart.length === 0 && <p className={styles.hint}>{t("items.order_empty")}</p>}
          {s.cart.map((l) => {
            const p = m?.products.find((x) => x.id === l.idProduct);
            return (
              <div key={l.idProduct} className={styles.cartLine}>
                <div className={styles.cartTop}>
                  <span className={styles.rowTitle}>{p ? pickText(p.name, language) : ""}</span>
                  <div className={styles.stepper}>
                    <button type="button" className={styles.step} data-help="cart-less" aria-label={t("less")} onClick={() => s.addToCart(l.idProduct, -1)}>
                      <Icon icon={l.quantity === 1 ? Trash2 : Minus} size={16} /></button>
                    <span className={`numeric ${styles.stepValue}`}>{formatNumber(l.quantity, language)}</span>
                    <button type="button" className={styles.step} data-help="cart-more" aria-label={t("more_one")} onClick={() => s.addToCart(l.idProduct, 1)}>
                      <Icon icon={Plus} size={16} /></button>
                  </div>
                </div>
                <Input label={t("note")} touch={touch} maxLength={200} value={l.note} onChange={(e) => s.setCartNote(l.idProduct, e.target.value)} />
              </div>
            );
          })}
          <Problem t={t} s={s} />
        </div>
      </div></div>
    </Modal>
  );
}

// ── one item ─────────────────────────────────────────────────────────────────────────────────────────────────────────
export function LineWindow({ t, language, s, touch }: P) {
  const l = s.win?.kind === "line" ? s.win.line : null;
  return (
    <Modal open={!!l} onClose={s.close} title={l ? pickText(l.name, language) : ""} icon={Receipt} context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin}
      footer={<div className={styles.actions}>
        <Button variant="quietDanger" touch={touch} data-help="line-wasted" disabled={s.busy} onClick={() => void s.cancelLine(true)}>
          <Icon icon={PackageX} />{t("line.wasted")}</Button>
        <Button variant="danger" touch={touch} className={styles.grow} data-help="line-put-back" loading={s.busy} onClick={() => void s.cancelLine(false)}>
          <Icon icon={Undo2} />{t("line.put_back")}</Button>
      </div>}>
      {l && (
        <div className={styles.form}>
          <div className={styles.facts}>
            <Fact label={t("line.quantity")} value={formatNumber(l.quantity, language, Number.isInteger(l.quantity) ? 0 : 2)} />
            <Fact label={t("line.price")} value={money(l.price, s.base, language)} />
            <Fact label={t("line.amount")} value={money(l.price * l.quantity, s.base, language)} />
          </div>
          {l.note && <p className={styles.hint}>{t("line.note", { note: l.note })}</p>}
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("line.warning")}</p>
          <Problem t={t} s={s} />
        </div>
      )}
    </Modal>
  );
}

function Fact({ label, value }: { label: string; value: ReactNode }) {
  return <div className={styles.fact}><span className={styles.fieldLabel}>{label}</span><strong className="numeric">{value}</strong></div>;
}

// ── the discount ─────────────────────────────────────────────────────────────────────────────────────────────────────
export function DiscountWindow({ t, language, s, touch }: P) {
  const b = s.bill;
  return (
    <Modal open={s.win?.kind === "discount"} onClose={s.close} title={t("discount")} icon={BadgePercent} context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin}
      footer={<div className={styles.actions}>
        {b?.discount && <Button variant="quietDanger" touch={touch} data-help="discount-remove" disabled={s.busy} onClick={() => void s.removeDiscount()}>
          <Icon icon={Trash2} />{t("remove")}</Button>}
        <Button variant="primary" touch={touch} className={styles.grow} data-help="discount-save" loading={s.busy} onClick={() => void s.saveDiscount()}>
          {t("save")}</Button>
      </div>}>
      {b && (
        <div className={styles.form}>
          <Choice label={t("discount.kind")} value={s.discount.type} data-help="discount-type" touch={touch}
            options={[{ id: "percent", label: t("discount.percent") }, { id: "amount", label: t("discount.amount") }]}
            onPick={(v) => s.setDiscountForm("type", v)} />
          {s.discount.type === "percent"
            ? <Input label={t("discount.percent_value")} touch={touch} inputMode="numeric" dir="ltr" value={s.discount.value}
                onChange={(e) => s.setDiscountForm("value", e.target.value)} />
            : <AmountPad value={s.discount.value} onChange={(v) => s.setDiscountForm("value", v)} label={t("discount.amount_value")}
                currency={b.base.code} decimals={b.base.decimals} eraseLabel={t("erase")} touch={touch} />}
          <div className={styles.facts}>
            <Fact label={t("discount.before")} value={money(b.total, b.base, language)} />
            <Fact label={t("discount.after")} value={s.discountPreview === null ? "—" : money(s.discountPreview, b.base, language)} />
          </div>
          <Problem t={t} s={s} />
        </div>
      )}
    </Modal>
  );
}

// ── a payment's fields (the payment window and closing with a payment): the choices beside the number pad on a wide
// window, over it on a narrow one (container query), so the whole window fits the screen ─────────────────────────────
function PayFields({ t, language, s, touch, top }: P & { top?: ReactNode }) {
  const b = s.bill!;
  const c = s.payCurrency ?? b.base;
  const pad = s.way === "pay" || s.win?.kind === "pay";
  return (
    <div className={styles.payWrap}><div className={styles.payGrid}>
      <div className={styles.form}>
        {top}
        {pad && <Choice label={t("pay.method")} value={s.pay.method} data-help="pay-method" touch={touch} fill
          options={METHODS.map((m) => ({ id: m.id, label: t(`method.${m.id}`), icon: m.icon }))} onPick={(v) => s.setPayField("method", v)} />}
        {pad && <SmoothHeight>
          {s.change > 0
            ? <p className={styles.change}><Icon icon={HandCoins} size={18} />{t("pay.change", { n: money(s.change, c, language) })}</p>
            : !c.isBase ? <p className={styles.hint}>{t("pay.other_currency", { n: money(s.left, b.base, language) })}</p> : null}
        </SmoothHeight>}
        <Problem t={t} s={s} />
      </div>
      {pad && <AmountPad value={s.pay.amount} onChange={(v) => s.setPayField("amount", v)} label={t("pay.amount")} currency={c.code}
        decimals={c.decimals} eraseLabel={t("erase")} touch={touch} currencies={b.currencies} currencyId={s.pay.idCurrency}
        onCurrency={(id) => s.setPayField("idCurrency", id)} currencyLabel={t("pay.currency")}>
        {c.isBase && s.left > 0 && <button type="button" className={styles.exact} data-help="pay-left"
          onClick={() => s.setPayField("amount", amountText(s.left, c.decimals))}>{t("pay.exact", { n: money(s.left, c, language) })}</button>}
      </AmountPad>}
    </div></div>
  );
}

export function PayWindow(p: P) {
  const { t, language, s, touch } = p;
  return (
    <Modal open={s.win?.kind === "pay"} onClose={s.close} title={t("pay")} icon={Banknote} context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin} wide
      footer={<Button variant="primary" touch={touch} className={styles.grow} data-help="pay-save" loading={s.busy} onClick={() => void s.savePayment()}>
        <Icon icon={Banknote} />{t("pay.save")}</Button>}>
      {s.bill && <PayFields {...p} />}
    </Modal>
  );
}

// ── one money row ────────────────────────────────────────────────────────────────────────────────────────────────────
export function MoneyWindow({ t, language, s, touch }: P) {
  const m = s.win?.kind === "money" ? s.win.money : null;
  return (
    <Modal open={!!m} onClose={s.close} title={m ? moneyType(t, m) : ""} icon={Ban} tone="danger" context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin}
      footer={<Button variant="danger" touch={touch} className={styles.grow} data-help="money-cancel" loading={s.busy} onClick={() => void s.cancelMoney()}>
        <Icon icon={Ban} />{t("money.cancel")}</Button>}>
      {m && (
        <div className={styles.form}>
          <div className={styles.facts}>
            <Fact label={t("pay.amount")} value={money(m.amount, m.currency, language)} />
            {m.method && <Fact label={t("pay.method")} value={t(`method.${m.method}`)} />}
          </div>
          <Input label={t("money.reason")} touch={touch} maxLength={200} value={s.note} onChange={(e) => s.setNote(e.target.value)} />
          <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("money.warning")}</p>
          <Problem t={t} s={s} />
        </div>
      )}
    </Modal>
  );
}

// ── closing the bill ─────────────────────────────────────────────────────────────────────────────────────────────────
export function CloseWindow(p: P) {
  const { t, language, s, touch } = p;
  const b = s.bill;
  const wide = !!b && s.left > 0;   // one width for every way, so switching never jumps
  return (
    <Modal open={s.win?.kind === "close"} onClose={s.close} title={t("close_bill")} icon={Lock} context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin} wide={wide}
      footer={<Button variant="primary" touch={touch} className={styles.grow} data-help="close-confirm" loading={s.busy} onClick={() => void s.closeBill()}>
        <Icon icon={Lock} />{t(s.left === 0 ? "close_bill" : `close.confirm.${s.way}`)}</Button>}>
      {b && (s.left === 0
        ? <div className={styles.form}><p className={styles.change}><Icon icon={Lock} size={18} />{t("close.all_paid")}</p><Problem t={t} s={s} /></div>
        : s.way === "pay"
          ? <PayFields {...p} top={<CloseTop {...p} />} />
          : <div className={styles.payWrap}><div className={styles.payGrid}>
              <div className={styles.form}><CloseTop {...p} /><Problem t={t} s={s} /></div>
              <SmoothHeight>
                {s.way === "debt" && <CustomerPick {...p} />}
                {s.way === "write_off" && <div className={styles.form}>
                  <Input label={t("close.write_off_reason")} touch={touch} maxLength={200} value={s.note} onChange={(e) => s.setNote(e.target.value)} />
                  <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("close.write_off_warning")}</p></div>}
              </SmoothHeight>
            </div></div>)}
    </Modal>
  );
}

/** How what is left is settled (the amount is in the question). */
function CloseTop({ t, language, s, touch }: P) {
  return (
    <>
      <Choice label={t("close.how", { n: money(s.left, s.base, language) })} value={s.way} data-help="close-way" touch={touch} fill onPick={s.chooseWay}
        options={[{ id: "pay", label: t("close.way.pay"), icon: Banknote }, { id: "debt", label: t("close.way.debt"), icon: Users },
          { id: "write_off", label: t("close.way.write_off"), icon: Ban }]} />
    </>
  );
}

/** Who owes it: a customer from the list (search by name or phone), or a new one. */
function CustomerPick({ t, s, touch }: P) {
  return (
    <div className={styles.form}>
      <label className={styles.search}><Icon icon={Search} size={18} />
        <Input label={t("close.customer_search")} touch={touch} value={s.customerSearch} onChange={(e) => s.setCustomerSearch(e.target.value)} /></label>
      <div className={styles.customers}>
        {s.customers === null && [0, 1, 2].map((i) => <Skeleton key={i} height={52} radius={14} />)}
        {s.shownCustomers.map((c) => (
          <button key={c.id} type="button" data-help="close-customer" aria-pressed={s.customer === c.id}
            className={`${styles.customer} ${s.customer === c.id ? styles.choiceOn : ""}`} onClick={() => s.setCustomer(c.id)}>
            <span className={styles.rowTitle}>{c.name}</span>{c.phone && <span className={styles.rowNote} dir="ltr">{c.phone}</span>}</button>
        ))}
        <button type="button" data-help="close-new-customer" aria-pressed={s.customer === "new"}
          className={`${styles.customer} ${s.customer === "new" ? styles.choiceOn : ""}`} onClick={() => s.setCustomer("new")}>
          <Icon icon={UserPlus} size={18} /><span className={styles.rowTitle}>{t("close.new_customer")}</span></button>
      </div>
      <Reveal show={s.customer === "new"} gap={10}>
        <div className={styles.pair}>
          <Input label={t("close.customer_name")} touch={touch} maxLength={100} value={s.newCustomer.name} onChange={(e) => s.setNewCustomer("name", e.target.value)} />
          <Input label={t("close.customer_phone")} touch={touch} inputMode="tel" dir="ltr" maxLength={20} value={s.newCustomer.phone}
            onChange={(e) => s.setNewCustomer("phone", e.target.value)} />
        </div>
      </Reveal>
    </div>
  );
}
