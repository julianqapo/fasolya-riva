// apps/staff/app/(restaurant)/bill/bill.sections.tsx — the Bill page's parts, as designed in parked/apple-design/ (owner,
// 2026-11-27); each view arranges them: Back and the dish search in the top bar; the menu (section chips and dish cards)
// where a dish's + puts it under "Not sent yet"; the bill (what is not sent yet, what is in the kitchen, the money taken,
// the totals, Pay and Send to kitchen or Close bill) on the right, or on the phone a floating bar that opens it as a sheet.
// Other changes open a window (bill.windows.tsx). Props in, callbacks out; no data access.
import { businessZone } from "@fasolya/services/zone";
import { AnimatePresence, m as motion } from "motion/react";
import { duration, easing } from "@fasolya/ui/motion";
import { useReduceMotion } from "@fasolya/ui/reduce-motion";
import { Ban, ChefHat, Lock, Minus, Package, Plus, Printer, QrCode, Send, Trash2, TriangleAlert, Wallet } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { AnimatedNumber } from "@fasolya/ui/components/AnimatedNumber";
import { formatMoney, formatNumber, type Language, formatDateTime } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import { useViewOnly } from "@fasolya/ui/view-only";
import type { BillMoney, Currency } from "@fasolya/services/bills";
import type { BillState } from "./bill.logic.ts";
import styles from "./bill.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { BackLink } from "@fasolya/ui/components/BackLink";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { SearchField as SharedSearch } from "@fasolya/ui/components/SearchField";
import { ViewSwitch } from "@fasolya/ui/components/ViewSwitch";

export type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; rtl: boolean; s: BillState; touch: boolean; phone?: boolean };   // phone: a window folds its number keys when it needs their room

export const money = (n: number, c: Currency | null, language: Language) => (c ? formatMoney(n, c.code, language) : "");
const MONEY_TYPES = ["payment", "debt", "write_off", "debt_write_off", "refund", "tip", "debt_payment"];
export const moneyType = (t: T, m: BillMoney) => t(
  m.type === "overpayment" ? (m.amount < 0 ? "money.overpayment_back" : "money.overpayment")
    : MONEY_TYPES.includes(m.type) ? `money.${m.type}` : "money.unknown"
);
const count = (n: number, language: Language) => formatNumber(n, language, Number.isInteger(n) ? 0 : 2);

/** The bill's name: its table, or takeaway with its number. */
export function billTitle(t: T, language: Language, s: BillState) {
  const b = s.bill;
  if (!b) return t("title");
  if (b.place) return t("table", { n: `${formatNumber(b.place.number, language)}${b.place.label ? ` ${b.place.label}` : ""}` });
  return t("takeaway_bill", { n: String(b.id) });
}

/** Back to the floor: a chevron before the title on a large screen and a tablet, as designed; on the phone, with its word. */
export function BillBack({ t, rtl, s, compact = false }: Pick<P, "t" | "rtl" | "s"> & { compact?: boolean }) {
  return (
    <BackLink compact={compact} rtl={rtl} label={compact ? t("to_floor") : t("floor")} name={t("to_floor")} data-help="obvious" onClick={s.back} />
  );
}

/** The table's QR icon: opens its join code, so a customer scans it and orders from their own phone (HOW A CUSTOMER
 *  JOINS A BILL). Only on an open bill at a table. */
export function JoinQrButton({ t, s }: Pick<P, "t" | "s">) {
  if (!s.joinLink) return null;
  return (
    <button type="button" className={styles.backIcon} data-help="join-qr" aria-label={t("join_qr")} title={t("join_qr")}
      onClick={(e) => s.open({ kind: "join" }, e.currentTarget.getBoundingClientRect())}><Icon icon={QrCode} size={16} /></button>
  );
}

/** Print: the bills printer prints this bill again, or its receipt once it is paid (BILL PRINT RULE). Not on a view-only
 *  screen (the hybrid cloud copy refuses it), nor on a bill with nothing on it. */
export function PrintButton({ t, s }: Pick<P, "t" | "s">) {
  const viewOnly = useViewOnly();
  if (!s.bill) return null;
  const label = t(s.bill.isClosed ? "print_receipt" : "print_bill");
  return (
    <button type="button" className={styles.backIcon} data-help="print" aria-label={label} title={label}
      disabled={viewOnly || s.printing || s.bill.lines.length === 0} aria-busy={s.printing} onClick={() => void s.printBill()}>
      <Icon icon={Printer} size={16} /></button>
  );
}

/** The dish search, at the end of the top bar beside the "?" (large screen, tablet), as designed. */
export function BillSearch({ t, s }: Pick<P, "t" | "s">) {
  return (
    <SharedSearch label={t("search")} value={s.search} onChange={s.setSearch} width={220} />
  );
}

/** The menu's sections as chips: All, then each section; the chosen one orange. */
export function SectionChips({ t, language, s, phone = false }: Omit<P, "touch" | "rtl"> & { phone?: boolean }) {
  const m = s.menu;
  if (!m) return null;
  // on the phone the chips sit in the shell's tool row under the title: the full width, with no strip of their own around them;
  // the list / cards switch at the row's end, outside the chips that scroll (owner, 2026-12-13)
  return (
    <div className={`${styles.chipBar} ${phone ? styles.chipBarPhone : ""}`}>
    <div className={`${styles.chips} ${phone ? styles.chipsPhone : ""}`}>
      {[{ id: null as number | null, name: t("sections.all") }, ...m.sections.map((x) => ({ id: x.id as number | null, name: pickText(x.name, language) }))]
        .map((x) => (
          <button key={x.id ?? "all"} type="button" data-help="picker-section" aria-pressed={s.section === x.id}
            className={`${styles.chip} ${s.section === x.id ? styles.chipOn : ""}`} onClick={() => s.setSection(x.id)}>{x.name}</button>
        ))}
    </div>
    <ViewSwitch value={s.view} onChange={s.setView} touch={phone} />
    </div>
  );
}

/** One less and one more for a dish not sent yet, with how many between; at one, "less" is a bin and takes it off. The same
 *  on the dish's card, its line under "Not sent yet" and its window (owner, 2026-12-13: "there is no button to increase or
 *  decrease … so the staff work as fast as possible"); small on the card and the line, which sit in rows of 44px. */
export function CartStepper({ t, language, s, idProduct, quantity, small = false }: Pick<P, "t" | "language" | "s">
  & { idProduct: number; quantity: number; small?: boolean }) {
  return (
    <span className={`${styles.stepper} ${small ? styles.stepperSmall : ""}`}>
      <button type="button" className={styles.step} data-help="obvious" aria-label={t(quantity === 1 ? "remove" : "less")} disabled={s.cartFrozen}
        onClick={() => s.addToCart(idProduct, -1)}><Icon icon={quantity === 1 ? Trash2 : Minus} size={small ? 14 : 16} /></button>
      <span className={`numeric ${styles.stepValue}`}>{formatNumber(quantity, language)}</span>
      <button type="button" className={styles.step} data-help="obvious" aria-label={t("more_one")} disabled={s.cartFrozen}
        onClick={() => s.addToCart(idProduct, 1)}><Icon icon={Plus} size={small ? 14 : 16} /></button>
    </span>
  );
}

/** The dishes, as compact rows (a small square beside the name and price, so about three times as many fit) or as cards
 *  with a big photo (s.view, owner 2026-12-13). The square or photo shows the dish's main photo, else its icon; tapping the
 *  dish opens its photos big (PhotoWindow); only its + puts one under "Not sent yet". */
export function DishGrid({ t, language, s, touch = false }: Omit<P, "touch" | "rtl"> & { touch?: boolean }) {
  const reduce = useReduceMotion();
  const m = s.menu;
  const cards = s.view === "cards";
  const cur = m ? { id: 0, code: m.currency.code, symbol: "", isBase: true } : s.base;
  // a bill that could not be read says so here, the page's main area, on every screen; the menu is never read for it, so
  // its placeholders would pulse forever (2026-12-10: "No bill was chosen" sat under 8 pulsing cards, and on a phone,
  // which has no bill column, only the cards showed)
  if (s.loadError) return (
    <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
      {s.loadError.endsWith("BILL_MISSING") ? <Button touch={touch} data-help="obvious" onClick={s.back}>{t("to_floor")}</Button>
        : retryHelps(s.loadError) && <Button touch={touch} data-help="obvious" onClick={s.retry}>{t("retry")}</Button>}</div>
  );
  if (s.bill?.isClosed) return <div className={styles.empty}><Icon icon={Lock} /><p>{t("closed_note")}</p></div>;
  if (s.menuError) return (
    <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.menuError)}</p>
      {retryHelps(s.menuError) && <Button touch={touch} data-help="obvious" onClick={s.retryMenu}>{t("retry")}</Button>}</div>
  );
  if (!m) return <div className={styles.grid}>{[0, 1, 2, 3, 4, 5, 6, 7].map((i) => <Skeleton key={i} height={64} radius={10} />)}</div>;
  if (s.products.length === 0) return <div className={styles.empty}><Icon icon={ChefHat} /><p>{t("empty.dishes")}</p></div>;
  // switching list / cards slides the new arrangement in (nothing pops in). Above it: the batches past their date could not
  // be read, so no dish can warn and the Bill says so, never "nothing expired" (CLEAR ERRORS; 2026-12-15)
  return (
    <>
    <Reveal show={!!m.expiredError}>
      <div className={styles.expiredUnread} role="alert">
        <Icon icon={TriangleAlert} size={16} /><p>{t("expired_unread")}</p>
        <Button touch={touch} data-help="obvious" onClick={s.retryMenu}>{t("retry")}</Button>
      </div>
    </Reveal>
    <AnimatePresence initial={false} mode="wait">
    <motion.div key={s.view} className={`${styles.grid} ${cards ? styles.cardGrid : ""}`}
      transition={{ duration: (reduce ? 120 : duration.base) / 1000, ease: easing.out }}
      initial={{ opacity: 0, y: reduce ? 0 : 12 }} animate={{ opacity: 1, y: 0 }} exit={{ opacity: 0, y: reduce ? 0 : -8 }}>
      {s.products.map((p) => {
        // a dish already under "Not sent yet" shows its stepper under its price
        const n = s.cart.find((l) => l.idProduct === p.id)?.quantity ?? 0;
        const name = pickText(p.name, language);
        const icon = <Icon icon={p.isPrepared ? ChefHat : Package} size={cards ? 36 : 26} />;
        const text = (
          <span className={styles.dishText}>
            <span className={styles.dishName}>{name}</span>
            <span className={`numeric ${styles.dishPrice}`}>{money(p.price ?? 0, cur, language)}</span>
          </span>
        );
        const show = (e: { currentTarget: Element }) => s.open({ kind: "photos", idProduct: p.id }, e.currentTarget.getBoundingClientRect());
        // only + adds the dish (owner, 2026-12-14: "only make the add button add the product, everything else will open the
        // image modal"); the rest opens its photos, or does nothing for a dish without one
        const square = (
          <span className={cards ? styles.cardIcon : styles.photo}>
            {icon}
            {p.photo && <img className={styles.dishImg} src={p.photo} alt="" loading="lazy" decoding="async"
              onLoad={(e) => { e.currentTarget.dataset.loaded = ""; }} onError={(e) => { e.currentTarget.hidden = true; }} />}
          </span>
        );
        return (
          <div key={p.id} className={`${styles.dish} ${n ? styles.dishOn : ""} ${cards ? styles.dishCard : ""}`}>
            <div className={styles.dishRow}>
              {p.photo
                ? <button type="button" data-help="dish-photo" className={styles.dishTap} aria-label={t("photos.open", { name })} onClick={show}>{square}{text}</button>
                : <div className={styles.dishTap}>{square}{text}</div>}
              {/* once the dish is under "Not sent yet", its stepper below takes over; + steps aside but keeps its place */}
              <span className={`${styles.stepper} ${styles.stepperSmall} ${styles.add}`} data-on={n > 0 ? "" : undefined}>
                <button type="button" className={styles.step} data-help="picker-dish" aria-label={t("add_one", { name })}
                  tabIndex={n > 0 ? -1 : undefined} disabled={s.cartFrozen} onClick={() => s.addToCart(p.id)}><Icon icon={Plus} size={14} /></button>
              </span>
            </div>
            <Reveal show={n > 0} gap={0}>
              <div className={styles.dishSteps}>{n > 0 && <CartStepper t={t} language={language} s={s} idProduct={p.id} quantity={n} small />}</div>
            </Reveal>
            {/* a sale takes the soonest expiry first: the waiter checks the date before serving it (EXPIRED STOCK RULE) */}
            <Reveal show={n > 0 && !!p.expired} gap={0}><p className={styles.expired}>{p.expired ? t("expired_warn", { n: count(p.expired, language) }) : ""}</p></Reveal>
          </div>
        );
      })}
    </motion.div>
    </AnimatePresence>
    </>
  );
}

/** The bill's totals (subtotal, discount, paid, left/total): pinned inside the bill column and sticky in the phone sheet. */
export function BillTotals({ t, language, s, sticky = false }: Omit<P, "rtl" | "touch"> & { sticky?: boolean }) {
  const b = s.bill;
  const c = s.base;
  return (
    <div className={`${styles.tot} ${sticky ? styles.sheetTot : ""}`}>
      <div><span>{t("subtotal")}</span><span className="numeric">{b ? money(b.total, c, language) : "…"}</span></div>
      <button type="button" className={styles.totButton} data-help="discount" disabled={!b || b.isClosed || b.lines.length === 0}
        onClick={(e) => s.open({ kind: "discount" }, e.currentTarget.getBoundingClientRect())}>
        <span>{b?.discount ? (b.discount.type === "percent"
          ? t("discount.percent_line", { n: formatNumber(b.discount.value, language, Number.isInteger(b.discount.value) ? 0 : 2) })
          : t("discount.amount_line")) : t("discount")}</span>
        <span className="numeric">{b?.discount ? <bdi dir="ltr">{`−${money(b.total - b.finalTotal, c, language)}`}</bdi> : t("discount.add")}</span>
      </button>
      {b && b.paid > 0 && <div><span>{t("paid")}</span><span className="numeric">{money(Math.min(b.paid, b.finalTotal), c, language)}</span></div>}
      <div className={styles.big}><span>{t(b && b.paid > 0 ? "left" : "total")}</span>
        <span className="numeric">{b && c ? <AnimatedNumber value={b.paid > 0 ? s.left : b.finalTotal}
          format={(n) => money(n, c, language)} /> : "…"}</span></div>
    </div>
  );
}

/** The bill's main buttons (Pay, Clear after a failed Send, Send or Close bill): in the bill column, or in the phone sheet's footer. */
export function BillActions({ t, language, s, touch, inFooter = false }: Omit<P, "rtl"> & { inFooter?: boolean }) {
  const b = s.bill;
  const waiting = s.cart.reduce((n, l) => n + l.quantity, 0);
  return (
    <div className={inFooter ? styles.actions : styles.acts}>
      <Button touch={touch} data-help="pay" disabled={!b || b.isClosed || s.left === 0}
        onClick={(e) => s.open({ kind: "pay" }, e.currentTarget.getBoundingClientRect())}>{t("pay_short")}</Button>
      {/* only a failed Send freezes the dishes; Clear drops them for a fresh start (FREEZE RULE). A window's own failed save never shows it */}
      {s.cartFrozen && waiting > 0 && <Button touch={touch} data-help="obvious" onClick={() => s.clearCart()}>{t("clear_cart")}</Button>}
      {waiting > 0
        ? <Button variant="primary" touch={touch} data-help="send" loading={s.busy} onClick={() => void s.send()}>
            <Icon icon={Send} flip />{t("send_count", { n: formatNumber(waiting, language) })}</Button>
        : <Button variant="primary" touch={touch} data-help="close-bill" disabled={!b || b.isClosed}
            onClick={(e) => s.open({ kind: "close" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Lock} />{t("close_bill")}</Button>}
    </div>
  );
}

/** The bill: its heading, what is not sent yet, what is in the kitchen, the money taken, the totals and its buttons. */
export function BillColumn({ t, language, s, touch, sheet = false }: Omit<P, "rtl"> & { sheet?: boolean }) {
  const b = s.bill;
  if (s.loadError) return null;   // said once, in the menu's place (DishGrid)
  const c = s.base;
  const cur = s.menu ? { id: 0, code: s.menu.currency.code, symbol: "", isBase: true } : c;
  const priceOf = (id: number) => s.menu?.products.find((p) => p.id === id);
  const waiting = s.cart.reduce((n, l) => n + l.quantity, 0);
  const rows = b ? b.money.filter((m) => !m.isReversal && !m.isChange) : [];
  return (
    <>
      <div className={styles.lines}>
        {b?.isClosed && <p className={styles.closedNote}><Icon icon={Lock} size={16} />{t("closed_note")}</p>}
        {s.cart.length > 0 && <div className={styles.sec}>{t("not_sent")}</div>}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.cart.map((l, i) => {
            const p = priceOf(l.idProduct);
            return (
              <ListRow key={`c${l.idProduct}`} index={i}>
                {/* the stepper at the start, the rest opens the dish's window (its note, take it off) */}
                <div className={styles.cartRow}>
                  <CartStepper t={t} language={language} s={s} idProduct={l.idProduct} quantity={l.quantity} small />
                  <button type="button" className={styles.cartOpen} data-help="cart-line"
                    onClick={(e) => s.open({ kind: "cart", idProduct: l.idProduct }, e.currentTarget.getBoundingClientRect())}>
                    <span className={styles.grow}>{p ? pickText(p.name, language) : ""}{l.note && <span className={styles.sub}>{l.note}</span>}
                      {!!p?.expired && <span className={styles.expiredLine}>{t("expired_warn", { n: count(p.expired, language) })}</span>}</span>
                    <span className="numeric">{money((p?.price ?? 0) * l.quantity, cur, language)}</span>
                  </button>
                </div>
              </ListRow>
            );
          })}
        </AnimatePresence>
        <div className={styles.sec}>{t("in_kitchen")}</div>
        {!b && [0, 1, 2].map((i) => <div key={i} className={styles.row}><Skeleton height={20} radius={6} /></div>)}
        {/* dishes already under "Not sent yet": point at Send, not back at the menu (2026-12-10) */}
        {b && b.lines.length === 0 && <p className={styles.emptyLine}>{t(waiting ? "empty.items_waiting" : "empty.items")}</p>}
        <AnimatePresence mode="popLayout" initial={false}>
          {b?.lines.map((l, i) => (
            <ListRow key={l.id} index={i}>
              <button type="button" className={styles.row} data-help="line" disabled={b.isClosed}
                onClick={(e) => s.open({ kind: "line", line: l }, e.currentTarget.getBoundingClientRect())}>
                <span className={`numeric ${styles.qty}`}>{count(l.quantity, language)}</span>
                <span className={styles.grow}><span className={styles.lineHead}>{pickText(l.name, language)}
                  <span className={`${styles.badge} ${l.isDone ? styles.badgeDone : styles.badgeCooking}`}>{t(l.isDone ? "line.ready" : "line.cooking")}</span></span>
                  {l.note && <span className={styles.sub}>{l.note}</span>}</span>
                <span className="numeric">{money(l.total, b.base, language)}</span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
        {rows.length > 0 && <div className={styles.sec}>{t("money")}</div>}
        <AnimatePresence mode="popLayout" initial={false}>
          {rows.map((m, i) => (
            <ListRow key={m.id} index={i}>
              <button type="button" className={`${styles.row} ${m.cancelled ? styles.cancelled : ""}`} data-help="money"
                disabled={b?.isClosed || m.cancelled} onClick={(e) => s.open({ kind: "money", money: m }, e.currentTarget.getBoundingClientRect())}>
                <span className={styles.qty}><Icon icon={m.cancelled ? Ban : Wallet} size={13} /></span>
                <span className={styles.grow}>{moneyType(t, m)}<span className={styles.sub}>{m.cancelled ? t("money.cancelled") : m.method ? t(`method.${m.method}`) : ""}</span></span>
                <span className="numeric">{money(m.amount, m.currency, language)}</span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <BillTotals t={t} language={language} s={s} sticky={sheet} />
      {!sheet && <BillActions t={t} language={language} s={s} touch={touch} />}
    </>
  );
}

/** The bill column's heading: how long the bill has been open, and its name. */
export function BillHead({ t, language, s }: Omit<P, "touch" | "rtl">) {
  return (
    <div className={styles.head}>
      <span className={styles.headSub}>{s.bill?.isClosed ? t("closed") : s.bill ? t("open_since", { time: formatDateTime(s.bill.openedAt, language,
        businessZone(), { hour: "2-digit", minute: "2-digit", hourCycle: "h23" }) }) : t("subtitle")}</span>
      {/* still loading: "Bill" alone, never "Bill — Bill" (rule 27) */}
      <b className={styles.headTitle}>{s.bill ? t("bill_of", { name: billTitle(t, language, s) }) : t("title")}</b>
      <span className={styles.headQr}><PrintButton t={t} s={s} /><JoinQrButton t={t} s={s} /></span>
    </div>
  );
}

/** The phone's floating bar: how many dishes, the total, what is not sent yet; Send, or Close bill once nothing waits. Tapped, the bill opens as a sheet. */
export function PhoneBar({ t, language, s }: Omit<P, "touch" | "rtl">) {
  const b = s.bill;
  const waiting = s.cart.reduce((n, l) => n + l.quantity, 0);
  const items = (b?.lines.reduce((n, l) => n + l.quantity, 0) ?? 0) + waiting;
  return (
    <div className={styles.phoneBar}>
      <button type="button" className={styles.phoneBarOpen} data-help="bill-sheet" onClick={(e) => s.open({ kind: "sheet" }, e.currentTarget.getBoundingClientRect())}>
        <span className={`numeric ${styles.count}`}>{formatNumber(items, language)}</span>
        <span className={styles.grow}><b className="numeric">{b ? money(b.finalTotal, s.base, language) : "…"}</b>
          <span className={styles.sub}>{waiting ? t("bar.not_sent", { n: formatNumber(waiting, language) }) : t("bar.see")}</span></span>
      </button>
      {/* nothing waiting: the same Close bill as the large screen, never a dead Send (owner, 2026-12-07) */}
      {waiting > 0 || !b || b.isClosed
        ? <Button variant="primary" touch data-help="send" disabled={waiting === 0} loading={s.busy} onClick={() => void s.send()}>
            <Icon icon={Send} flip />{t("send")}</Button>
        : <Button variant="primary" touch data-help="close-bill"
            onClick={(e) => s.open({ kind: "close" }, e.currentTarget.getBoundingClientRect())}><Icon icon={Lock} />{t("close_bill")}</Button>}
    </div>
  );
}
