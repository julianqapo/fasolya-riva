// apps/staff/app/(restaurant)/bill/bill.windows.tsx — the Bill page's windows (ADD AND CHANGE IN A WINDOW), each made for
// what it records: one dish not sent yet (how many, its note), the phone's bill as a sheet, one item (cancel:
// put back or wasted), the discount (percent or amount, the new total in view), a payment (currency, method, a number
// pad, what happens to the extra), one money row (cancel it), and closing the bill (payments, parts on the tabs of several
// people, a write-off, in any mix). Props in, callbacks out; no data access.
import { useViewOnly } from "@fasolya/ui/view-only";
import { PhotoSlides } from "@fasolya/ui/components/PhotoSlides";
import { ArrowRightLeft, Banknote, Images, BadgePercent, Ban, CreditCard, HandCoins, Landmark, Lock, PackageX, Plus, Receipt,
  Smartphone, Trash2, TriangleAlert, Undo2, UserPlus, Users, X, QrCode as QrIcon } from "lucide-react";
import type { ReactNode } from "react";
import { AmountPad } from "@fasolya/ui/components/AmountPad";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { QrCode } from "@fasolya/ui/components/QrCode";
import { Reveal, SmoothHeight } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { retryHelps } from "@fasolya/services/errors";
import { amountText, formatNumber, formatQuantity, groupAmount, ungroupAmount } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import type { DebtRequest, PaymentMethod } from "@fasolya/services/bills";
import { errorKey, type ExtraWay } from "./bill.logic.ts";
import { BillActions, BillColumn, billTitle, CartStepper, money, moneyType, type P } from "./bill.sections.tsx";
import styles from "./bill.module.css";

const METHODS: { id: PaymentMethod; icon: typeof Banknote }[] = [
  { id: "cash", icon: Banknote }, { id: "card", icon: CreditCard }, { id: "transfer", icon: Landmark }];

function Problem({ t, s }: Pick<P, "t" | "s">) {
  return (
    <Reveal show={!!s.problem} gap={12}>
      <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.problem ? s.problemText(s.problem) : ""}</p>
    </Reveal>
  );
}

/** After a saved payment whose bill could not be read again: the amounts on screen are old, so no money is taken until Try again
 *  (or the live update) brings the bill. */
function Unread({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return (
    <Reveal show={s.unread} gap={0}>
      <div className={`${styles.warn} ${styles.unread}`} role="alert"><Icon icon={TriangleAlert} size={18} /><p>{t("pay.unread")}</p>
        <Button touch={touch} data-help="obvious" loading={s.busy} onClick={() => void s.readAgain()}>{t("retry")}</Button></div>
    </Reveal>
  );
}

// ── a dish's photos, big (owner, 2026-12-13): swiped or Previous / Next, and its price with one more in the footer ──────
/** Opened by tapping a dish's photo, on a row or a card. Every photo of the dish is read when it opens (until then, the main
 *  one); it keeps the dish while the window shrinks away. The footer adds it to "Not sent yet", or shows − and + once it is. */
export function PhotoWindow({ t, language, s, touch }: P) {
  const p = s.viewed;
  const n = p ? s.cart.find((l) => l.idProduct === p.id)?.quantity ?? 0 : 0;
  const cur = s.menu ? { id: 0, code: s.menu.currency.code, symbol: "", isBase: true } : s.base;
  const name = p ? pickText(p.name, language) : "";
  return (
    <Modal frozen={s.frozen} help={null} open={s.win?.kind === "photos"} onClose={s.close} title={name} icon={Images} context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin}
      footer={p && <div className={styles.photoFoot}>
        <span className="numeric">{money(p.price ?? 0, cur, language)}</span>
        {n > 0 ? <CartStepper t={t} language={language} s={s} idProduct={p.id} quantity={n} />
          : <Button variant="primary" touch={touch} data-help="photo-add" disabled={s.cartFrozen} onClick={() => s.addToCart(p.id)}><Icon icon={Plus} />{t("photo_add")}</Button>}
      </div>}>
      {p && <PhotoSlides key={`${p.id}:${s.viewedUrls.length}`} urls={s.viewedUrls} name={name} touch={touch} big />}
    </Modal>
  );
}

// ── one dish not sent yet: how many, its note, take it off ──────────────────────────────────────────────────────────────
export function CartWindow({ t, language, s, touch }: P) {
  const id = s.win?.kind === "cart" ? s.win.idProduct : null;
  const shownId = useLast(id);
  const l = shownId === null ? null : s.cart.find((x) => x.idProduct === shownId) ?? null;
  const p = shownId === null ? null : s.menu?.products.find((x) => x.id === shownId) ?? null;
  const cur = s.menu ? { id: 0, code: s.menu.currency.code, symbol: "", isBase: true } : s.base;
  return (
    <Modal frozen={s.cartFrozen} help={null} open={id !== null} onClose={s.close} back={s.fromSheet ? { label: t("to_bill"), onBack: s.done } : undefined} title={p ? pickText(p.name, language) : ""} icon={Receipt} context={t("not_sent")}
      closeLabel={t("close")} origin={s.origin}
      footer={<div className={styles.actions}>
        <Button variant="quietDanger" touch={touch} data-help="cart-remove" disabled={s.cartFrozen} onClick={() => { if (l) s.addToCart(l.idProduct, -l.quantity); s.done(); }}>
          <Icon icon={Trash2} />{t("remove")}</Button>
        <Button variant="primary" touch={touch} data-help="obvious" onClick={s.done}>{t("done")}</Button>
      </div>}>
      {l && (
        <div className={styles.form}>
          <div className={styles.cartTop}>
            <span className="numeric">{money((p?.price ?? 0) * l.quantity, cur, language)}</span>
            <CartStepper t={t} language={language} s={s} idProduct={l.idProduct} quantity={l.quantity} />
          </div>
          <Input label={t("note")} touch={touch} maxLength={200} value={l.note} onChange={(e) => s.setCartNote(l.idProduct, e.target.value)} />
          {/* a saved note tapped is added to the dish's note (a second tap leaves it once) */}
          {s.savedNotes.length > 0 && (
            <div className={styles.noteChips}>
              {s.savedNotes.map((n) => {
                const has = l.note.split(", ").includes(n);
                return <button key={n} type="button" className={`${styles.noteChip} ${has ? styles.noteChipOn : ""}`} data-help="saved-note" aria-pressed={has}
                  onClick={() => { if (!has) s.setCartNote(l.idProduct, [l.note.trim(), n].filter(Boolean).join(", ").slice(0, 200)); }}>{n}</button>;
              })}
            </div>
          )}
        </div>
      )}
    </Modal>
  );
}

// ── the phone: the bill itself as a sheet ────────────────────────────────────────────────────────────────────────────
export function SheetWindow({ t, language, s, touch }: P) {
  return (
    <Modal frozen={s.frozen} help={null} open={s.win?.kind === "sheet"} onClose={s.close} title={t("bill_of", { name: billTitle(t, language, s) })} icon={Receipt}
      context={t("subtitle")} closeLabel={t("close")} origin={s.origin}
      footer={!s.loadError ? <BillActions t={t} language={language} s={s} touch={touch} inFooter /> : undefined}>
      <div className={styles.sheet}>
        {/* the phone's "Wants bill" and Move (the Floor's details column has them on a tablet and a large screen) */}
        {s.bill && !s.bill.isClosed && (
          <div className={styles.sheetTools}>
            <Button touch={touch} data-help="bill-ask" disabled={s.busy} aria-pressed={!!s.bill.billRequestedAt} onClick={() => s.requestBill()}>
              <Icon icon={HandCoins} />{t(s.bill.billRequestedAt ? "bill_unask" : "bill_ask")}</Button>
            {s.bill.place && <Button touch={touch} data-help="bill-move" disabled={s.busy}
              onClick={(e) => s.open({ kind: "move" }, e.currentTarget.getBoundingClientRect())}><Icon icon={ArrowRightLeft} />{t("move")}</Button>}
          </div>
        )}
        <Problem t={t} s={s} />
        <BillColumn t={t} language={language} s={s} touch={touch} sheet />
      </div>
    </Modal>
  );
}

// ── Move: the free tables as small cards; a tap moves the bill there with everything on it (move_bill) ─────────────
/** The table's join code: the customer scans it with their phone's camera (or the app's Scan) and joins this bill, to
 *  order from their phone and see it (HOW A CUSTOMER JOINS A BILL). It stays the same while the bill is open, and stops
 *  working once it is closed (JOIN CODE RULE). */
export function JoinWindow({ t, language, s }: P) {
  return (
    <Modal frozen={s.frozen} help={null} open={s.win?.kind === "join"} onClose={s.close} title={t("join_qr")} icon={QrIcon} context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin}>
      <div className={styles.form}>
        <div className={styles.qrBox}>{s.joinLink && <QrCode text={s.joinLink} label={t("join_qr")} size={240} />}</div>
        <p className={styles.hint}>{t("join_hint")}</p>
      </div>
    </Modal>
  );
}

export function MoveWindow({ t, language, s, touch }: P) {
  const viewOnly = useViewOnly();   // a hybrid business on its cloud address changes nothing (shared/ui/view-only.ts)
  return (
    <Modal frozen={s.frozen} help={null} open={s.win?.kind === "move"} onClose={s.close} back={s.fromSheet ? { label: t("to_bill"), onBack: s.done } : undefined}
      title={t("move_title", { n: s.bill?.place ? formatNumber(s.bill.place.number, language) : "" })} icon={ArrowRightLeft}
      context={billTitle(t, language, s)} closeLabel={t("close")} origin={s.origin}>
      <div className={styles.form}>
        <p className={styles.hint}>{t("move_hint")}</p>
        {s.freePlaces === null ? <Skeleton height={64} radius={12} /> : s.freePlaces.length === 0 ? <p className={styles.hint}>{t("move_none")}</p> : (
          <div className={styles.moveGrid}>
            {s.freePlaces.map((p) => (
              <button key={p.id} type="button" className={styles.moveTable} data-help="move-to" disabled={viewOnly || s.busy} onClick={() => void s.moveTo(p)}>
                {`${formatNumber(p.number, language)}${p.label ? ` ${p.label}` : ""}`}</button>
            ))}
          </div>
        )}
        <Reveal show={!!s.problem} gap={16}>
          <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.problem ? t(s.problem === "PLACE_TAKEN" || s.problem === "PLACE_UNAVAILABLE" ? `error.move.${s.problem}` : errorKey(s.problem)) : ""}</p>
        </Reveal>
      </div>
    </Modal>
  );
}

// ── one item ─────────────────────────────────────────────────────────────────────────────────────────────────────────
export function LineWindow({ t, language, s, touch }: P) {
  const active = s.win?.kind === "line" ? s.win.line : null;
  const l = useLast(active);
  return (
    <Modal frozen={s.frozen} help={null} open={!!active} onClose={s.close} back={s.fromSheet ? { label: t("to_bill"), onBack: s.done } : undefined} title={l ? pickText(l.name, language) : ""} icon={Receipt} context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin}
      footer={<div className={styles.actions}>
        <Button variant="quietDanger" touch={touch} data-help="line-wasted" disabled={s.busy} onClick={() => s.cancelLine(true)}>
          <Icon icon={PackageX} />{t("line.wasted")}</Button>
        <Button variant="danger" touch={touch} data-help="line-put-back" loading={s.busy} onClick={() => void s.cancelLine(false)}>
          <Icon icon={Undo2} flip />{t("line.put_back")}</Button>
      </div>}>
      {l && (
        <div className={styles.form}>
          <div className={styles.facts}>
            <Fact label={t("line.quantity")} value={formatQuantity(l.quantity, language)} />
            <Fact label={t("line.price")} value={money(l.price, s.base, language)} />
            <Fact label={t("line.amount")} value={money(l.total, s.base, language)} />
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
    <Modal frozen={s.frozen} help={null} open={s.win?.kind === "discount"} onClose={s.close} back={s.fromSheet ? { label: t("to_bill"), onBack: s.done } : undefined} title={t("discount")} icon={BadgePercent} context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin}
      footer={<div className={styles.actions}>
        {b?.discount && <Button variant="quietDanger" touch={touch} data-help="discount-remove" disabled={s.busy} onClick={() => s.removeDiscount()}>
          <Icon icon={Trash2} />{t("remove")}</Button>}
        <Button variant="primary" touch={touch} data-help="obvious" loading={s.busy} onClick={() => void s.saveDiscount()}>
          {t("save")}</Button>
      </div>}>
      {b && (
        <div className={styles.form}>
          <Choice label={t("discount.kind")} value={s.discount.type} data-help="discount-type" touch={touch}
            options={[{ id: "percent", label: t("discount.percent") }, { id: "amount", label: t("discount.amount") }]}
            onPick={(v) => s.setDiscountForm("type", v)} />
          {s.discount.type === "percent"
            ? <Input label={t("discount.percent_value")} touch={touch} inputMode="decimal" dir="ltr" value={s.discount.value}
                onChange={(e) => s.setDiscountForm("value", e.target.value)} />
            : <AmountPad value={s.discount.value} onChange={(v) => s.setDiscountForm("value", v)} label={t("discount.amount_value")}
                currency={b.base.code} eraseLabel={t("erase")} touch={touch} />}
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
function PayFields({ t, language, s, touch, phone, top }: P & { top?: ReactNode }) {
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
          {/* beyond what is left: cash asks what happens to the extra (shown in the base currency, at the owner's rate);
              a card, a transfer or a bill with nothing left keeps it as a tip */}
          {s.extra > 0 && s.canGiveBack ? <div className={styles.form}>
            <Choice label={t("pay.extra", { n: money(s.extra, b.base, language) })} value={s.extraWay ?? ""} data-help="pay-extra" touch={touch} fill
              options={[{ id: "tip", label: t("pay.extra.tip") }, { id: "change", label: t("pay.extra.change") }, { id: "part", label: t("pay.extra.part") }]}
              onPick={(v) => s.setExtraWay(v as ExtraWay)} />
            {/* the currency the change goes back in, when the business uses more than one (CHANGE CURRENCY RULE) */}
            <Reveal show={(s.extraWay === "change" || s.extraWay === "part") && s.changeCurrencies.length > 1} gap={0}>
              <Choice label={t("pay.change_in")} value={s.changeCur?.id ?? b.base.id} data-help="pay-change-currency" touch={touch} fill
                options={s.changeCurrencies.map((x) => ({ id: x.id, label: x.code }))} onPick={s.setChangeCurrency} />
            </Reveal>
            <Reveal show={s.extraWay === "part"} gap={0}>
              <Input label={t("pay.back", { c: (s.changeCur ?? b.base).code })} touch={touch} inputMode="decimal" dir="ltr" value={groupAmount(s.giveBack)} onChange={(e) => s.setGiveBack(ungroupAmount(e.target.value))} />
            </Reveal>
            <Reveal show={s.change > 0} gap={0}>
              <p className={styles.change}><Icon icon={HandCoins} size={18} />{t("pay.change", { n: money(s.change, s.changeCur ?? b.base, language) })}</p>
            </Reveal>
          </div>
            : s.extra > 0 ? <p className={styles.change}><Icon icon={HandCoins} size={18} />{t("pay.extra_tip", { n: money(s.extra, b.base, language) })}</p>
            : !c.isBase ? <p className={styles.hint}>{t("pay.other_currency", { n: money(s.due, b.base, language) })}</p> : null}
        </SmoothHeight>}
        <Problem t={t} s={s} />
      </div>
      {pad && <AmountPad value={s.pay.amount} onChange={(v) => s.setPayField("amount", v)} label={t("pay.amount")} currency={c.code}
        eraseLabel={t("erase")} touch={touch} currencies={b.currencies} currencyId={s.pay.idCurrency}
        onCurrency={(id) => s.setPayField("idCurrency", id)} currencyLabel={t("pay.currency")}
        fold={phone && (s.unread || (s.extra > 0 && s.canGiveBack))}>
        {c.isBase && s.due > 0 && <button type="button" className={styles.exact} data-help="pay-left"
          onClick={s.payDue}>{t("pay.exact", { n: money(s.due, c, language) })}</button>}
      </AmountPad>}
    </div></div>
  );
}

export function PayWindow(p: P) {
  const { t, language, s, touch } = p;
  return (
    <Modal frozen={s.frozen} help={null} open={s.win?.kind === "pay"} onClose={s.close} back={s.fromSheet ? { label: t("to_bill"), onBack: s.done } : undefined} title={t("pay")} icon={Banknote} context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin} wide
      footer={<Button variant="primary" touch={touch} data-help="pay-save" loading={s.busy} disabled={s.unread} onClick={() => void s.savePayment()}>
        <Icon icon={Banknote} />{t("pay.save")}</Button>}>
      {s.bill && <PayFields {...p} top={<Unread {...p} />} />}
    </Modal>
  );
}

// ── one money row ────────────────────────────────────────────────────────────────────────────────────────────────────
export function MoneyWindow({ t, language, s, touch }: P) {
  const active = s.win?.kind === "money" ? s.win.money : null;
  const m = useLast(active);
  return (
    <Modal frozen={s.frozen} help={null} open={!!active} onClose={s.close} back={s.fromSheet ? { label: t("to_bill"), onBack: s.done } : undefined} title={m ? moneyType(t, m) : ""} icon={Ban} tone="danger" context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin}
      footer={<Button variant="danger" touch={touch} data-help="money-cancel" loading={s.busy} onClick={() => void s.cancelMoney()}>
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

// ── closing the bill: Total / Paid / Still to settle at the top; payments (saved at once), parts on the tabs of several
// people and a write-off in any mix below; Close only once nothing is still to settle (0229, 0253). Example: Sara pays $50,
// Omar 20,000 by card, 10,000 goes on Omar's tab, 6,000 on Ali's, and 5,000 is written off ─────────────────────────────
export function CloseWindow(p: P) {
  const { t, language, s, touch } = p;
  const viewOnly = useViewOnly();   // a hybrid business on its cloud address asks nothing (HYBRID_READ_ONLY)
  const b = s.bill;
  const open = !!b && s.left > 0;
  const rest = (own: number) => Math.max(0, s.still + own);   // what this part can still take: what is left after the others
  return (
    <Modal frozen={s.frozen} help={null} open={s.win?.kind === "close"} onClose={s.close} back={s.fromSheet ? { label: t("to_bill"), onBack: s.done } : undefined} title={t("close_bill")} icon={Lock} context={billTitle(t, language, s)}
      closeLabel={t("close")} origin={s.origin} wide={open}
      footer={<div className={styles.actions}>
        {open && s.way === "pay" && <Button touch={touch} data-help="close-pay" loading={s.busy} disabled={s.unread} onClick={() => void s.savePayment()}>
          <Icon icon={Banknote} />{t("pay.save")}</Button>}
        {/* a guest with the app chosen who has no open request: ask them on their phone first (DEBT CONFIRMED FIRST RULE) */}
        {open && s.way === "debt" && s.seat !== null && !open_(s.requestOf(s.seat)) && <Button touch={touch} data-help="close-ask" loading={s.busy}
          disabled={viewOnly} onClick={() => void s.askDebt()}><Icon icon={Smartphone} />{t("close.ask")}</Button>}
        {/* a customer chosen: on the tab with the amount typed, so the next person can be chosen (SEVERAL ON THE TAB RULE) */}
        {open && s.way === "debt" && s.customer !== null && <Button touch={touch} data-help="close-add-tab" loading={s.busy}
          onClick={() => void s.addToTab()}><Icon icon={Plus} />{t("close.add_tab")}</Button>}
        <Button variant="primary" touch={touch} data-help="close-confirm" disabled={s.busy || s.unread} onClick={() => s.closeBill()}>
          <Icon icon={Lock} />{t("close_bill")}</Button>
      </div>}>
      {b && (!open
        ? <div className={styles.form}>
            <p className={styles.change}><Icon icon={Lock} size={18} />{t("close.all_paid")}</p>
            {/* paid above the total (a dish cancelled after paying): the extra goes back at closing, by the way chosen */}
            {s.overpaid > 0 && <Choice label={t("close.refund", { n: money(s.overpaid, b.base, language) })} value={s.refundMethod} data-help="close-refund"
              touch={touch} fill options={METHODS.map((m) => ({ id: m.id, label: t(`method.${m.id}`), icon: m.icon }))} onPick={s.setRefundMethod} />}
            {/* and in which currency, when the business uses more than one (REFUND CURRENCY RULE) */}
            <Reveal show={s.overpaid > 0 && s.changeCurrencies.length > 1} gap={12}>
              <Choice label={t("close.refund_in")} value={s.refundCurrency ?? b.base.id} data-help="close-refund-currency" touch={touch} fill
                options={s.changeCurrencies.map((c) => ({ id: c.id, label: c.code }))} onPick={s.setRefundCurrency} />
            </Reveal>
            <Problem t={t} s={s} />
          </div>
        : s.way === "pay"
          ? <PayFields {...p} top={<CloseTop {...p} />} />
          : <div className={styles.payWrap}><div className={styles.payGrid}>
              <div className={styles.form}>
                <CloseTop {...p} />
                {s.way === "debt" && <CustomerPick {...p} />}
                {s.way === "write_off" && <>
                  <Input label={t("close.write_off_reason")} touch={touch} maxLength={200} value={s.note} onChange={(e) => s.setNote(e.target.value)} />
                  <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("close.write_off_warning")}</p></>}
                <Problem t={t} s={s} />
              </div>
              {/* the phone folds the debt's keys: the customer list needs the room, and "Exactly …" fills the usual amount */}
              {s.way === "debt"
                ? <AmountPad value={s.debt} onChange={s.setDebt} label={t("close.debt_amount")} currency={b.base.code}
                    eraseLabel={t("erase")} touch={touch} fold={p.phone}>
                    {rest(s.typedCounts) > 0 && <button type="button" className={styles.exact} data-help="close-rest"
                      onClick={() => s.setDebt(amountText(rest(s.typedCounts)))}>{t("pay.exact", { n: money(rest(s.typedCounts), b.base, language) })}</button>}
                  </AmountPad>
                : <AmountPad value={s.writeOff} onChange={s.setWriteOff} label={t("close.write_off_amount")} currency={b.base.code}
                    eraseLabel={t("erase")} touch={touch}>
                    {rest(s.writeOffAmount) > 0 && <button type="button" className={styles.exact} data-help="close-rest"
                      onClick={() => s.setWriteOff(amountText(rest(s.writeOffAmount)))}>{t("pay.exact", { n: money(rest(s.writeOffAmount), b.base, language) })}</button>}
                  </AmountPad>}
            </div></div>)}
    </Modal>
  );
}

/** Where the bill stands (Total / Paid / Still to settle, after the debt and the write-off typed) and which part is being
 *  filled in. */
function CloseTop({ t, language, s, touch }: P) {
  const b = s.bill!;
  return (
    <>
      <div className={styles.totals}>
        <Fact label={t("total")} value={money(b.finalTotal, b.base, language)} />
        <Fact label={t("paid")} value={money(b.paid, b.base, language)} />
        <Fact label={t("close.still")} value={money(s.still, b.base, language)} />
      </div>
      <Unread t={t} s={s} touch={touch} />
      {/* the debt and the write-off typed are more than what is left: say by how much, before Close is tapped */}
      <Reveal show={s.still < 0} gap={0}>
        <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("close.too_much", { n: money(-s.still, b.base, language) })}</p>
      </Reveal>
      <Choice label={t("close.part")} hideLabel value={s.way} data-help="close-way" touch={touch} fill onPick={s.chooseWay}
        options={[{ id: "pay", label: t("close.way.pay"), icon: Banknote }, { id: "debt", label: t("close.way.debt"), icon: Users },
          // only for a login that may save it (corrections): nobody fills in what they cannot save
          ...(s.canWriteOff ? [{ id: "write_off" as const, label: t("close.way.write_off"), icon: Ban }] : [])]} />
    </>
  );
}

/** A request still open: waiting for the guest's answer, or confirmed. */
const open_ = (r: DebtRequest | null) => r !== null && r.status !== "denied";

/** The guests with the app at this bill, by nickname only (never a phone or an email), each with what they were asked: a
 *  guest is chosen, asked on their phone, and the debt can go on them once they confirm; their name and the phone they
 *  shared show only then, so staff can call them if they never come back to pay. ✕ takes a request back while the bill is
 *  open. Example: Omar at table 5 confirms 10,000 IQD; the cashier sees "Omar Saleh · 0770 123 4567" and closes. */
function Guests({ t, language, s, touch }: P) {
  const viewOnly = useViewOnly();
  const b = s.bill!;
  const d = s.debts;
  if (d === null && s.debtsError) return (
    <div className={styles.form}>
      <h3 className={styles.sectionTitle}>{t("close.at_table")}</h3>
      <div className={styles.warn} role="alert"><Icon icon={TriangleAlert} size={18} /><span>{t(errorKey(s.debtsError))}</span>
        {retryHelps(s.debtsError) && <Button touch={touch} data-help="obvious" onClick={s.retryDebts}>{t("retry")}</Button>}</div>
    </div>
  );
  if (d === null) return <div className={styles.customers}>{[0, 1].map((i) => <Skeleton key={i} height={52} radius={14} />)}</div>;
  // everyone seated now, and anyone asked who has left since (a confirmed debt still counts after they leave)
  const joins = [...new Set([...d.people.map((x) => x.idJoin), ...d.requests.map((x) => x.idJoin)])];
  if (joins.length === 0) return null;
  const nick = (idJoin: number) => d.people.find((x) => x.idJoin === idJoin)?.nickname ?? d.requests.find((x) => x.idJoin === idJoin)?.nickname
    ?? t("close.guest", { n: formatNumber(joins.indexOf(idJoin) + 1, language) });
  return (
    <div className={styles.form}>
      <h3 className={styles.sectionTitle}>{t("close.at_table")}</h3>
      <div className={`${styles.customers} ${styles.guests}`}>
        {joins.map((idJoin) => {
          const r = s.requestOf(idJoin);
          const n = r ? money(r.amount, b.base, language) : "";
          return (
            <div key={idJoin} className={styles.guest}>
              <button type="button" data-help="close-guest" aria-pressed={s.seat === idJoin}
                className={`${styles.customer} ${styles.guestPick} ${s.seat === idJoin ? styles.choiceOn : ""}`} onClick={() => s.setSeat(idJoin)}>
                <span className={styles.rowTitle}>{r?.status === "confirmed" && r.name ? r.name : nick(idJoin)}</span>
                {r?.status === "confirmed" && r.phone && <span className={styles.rowNote} dir="ltr">{r.phone}</span>}
                <span className={styles.rowNote}>{!r ? t("close.guest_none") : t(`close.guest_${r.status}`, { n })}</span>
              </button>
              {r && <button type="button" className={styles.guestRemove} data-help="close-take-back" aria-label={t("close.take_back")}
                disabled={viewOnly || s.busy} onClick={() => void s.removeDebt(r.id)}><Icon icon={X} size={18} /></button>}
            </div>
          );
        })}
      </div>
      {/* the account's name is already another customer's: their full name, for this business's list (CUSTOMER NAME RULE) */}
      <Reveal show={s.seatNeedsName} gap={0}>
        <Input label={t("close.seat_name")} touch={touch} maxLength={200} value={s.seatName} onChange={(e) => s.setSeatName(e.target.value)} />
      </Reveal>
    </div>
  );
}

/** The customers without the app put on the tab so far, each with their part (SEVERAL ON THE TAB RULE): tapped, back into the
 *  pad to change it; ✕ takes them off. The guests with the app are on it through their requests, listed with the guests. */
function OnTab({ t, language, s }: P) {
  const b = s.bill!;
  if (s.tabList.length === 0) return null;
  return (
    <div className={styles.form}>
      <h3 className={styles.sectionTitle}>{t("close.on_tab")}</h3>
      <div className={`${styles.customers} ${styles.guests}`}>
        {s.tabList.map((c) => (
          <div key={c.idCustomer} className={styles.guest}>
            <button type="button" data-help="close-tab-person" className={`${styles.customer} ${styles.guestPick}`} onClick={() => s.setCustomer(c.idCustomer)}>
              <span className={styles.rowTitle}>{c.name}</span>
              <span className={styles.rowNote}>{money(c.amount, b.base, language)}</span>
            </button>
            <button type="button" className={styles.guestRemove} data-help="close-tab-remove" aria-label={t("close.tab_remove")}
              disabled={s.busy} onClick={() => s.removeFromTab(c.idCustomer)}><Icon icon={X} size={18} /></button>
          </div>
        ))}
      </div>
    </div>
  );
}

/** Who owes it: guests at this table with the app, customers from the list (search by name or phone), or a new one; several
 *  of them, each with their own part. */
function CustomerPick(p: P) {
  const { t, s, touch } = p;
  return (
    <div className={styles.form}>
      <OnTab {...p} />
      <Guests {...p} />
      <h3 className={styles.sectionTitle}>{t("close.your_customers")}</h3>
      <Input label={t("close.customer_search")} touch={touch} type="search" value={s.customerSearch} onChange={(e) => s.setCustomerSearch(e.target.value)} />
      <div className={styles.customers}>
        {s.customers === null && s.customersError
          ? <div className={styles.warn} role="alert"><Icon icon={TriangleAlert} size={18} /><span>{t(errorKey(s.customersError))}</span>
              {retryHelps(s.customersError) && <Button touch={touch} data-help="obvious" onClick={s.retryCustomers}>{t("retry")}</Button>}</div>
          : s.customers === null && [0, 1, 2].map((i) => <Skeleton key={i} height={52} radius={14} />)}
        {s.shownCustomers.map((c) => (
          <button key={c.id} type="button" data-help="close-customer" aria-pressed={s.customer === c.id}
            className={`${styles.customer} ${s.customer === c.id ? styles.choiceOn : ""}`} onClick={() => s.setCustomer(c.id)}>
            <span className={styles.rowTitle}>{c.name}</span>{c.phone && <span className={styles.rowNote} dir="ltr">{c.phone}</span>}</button>
        ))}
        <button type="button" data-help="close-new-customer" aria-pressed={s.customer === "new"}
          className={`${styles.customer} ${s.customer === "new" ? styles.choiceOn : ""}`} onClick={() => s.setCustomer("new")}>
          <Icon icon={UserPlus} size={18} /><span className={styles.rowTitle}>{t("close.new_customer")}</span></button>
      </div>
      <Reveal show={s.customer === "new"} gap={12}>
        <div className={styles.pair}>
          <Input label={t("close.customer_name")} touch={touch} maxLength={100} value={s.newCustomer.name} onChange={(e) => s.setNewCustomer("name", e.target.value)} />
          <Input label={t("close.customer_phone")} touch={touch} inputMode="tel" dir="ltr" maxLength={20} value={s.newCustomer.phone}
            onChange={(e) => s.setNewCustomer("phone", e.target.value)} />
        </div>
      </Reveal>
    </div>
  );
}
