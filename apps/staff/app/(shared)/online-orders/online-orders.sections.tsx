// apps/staff/app/(shared)/online-orders/online-orders.sections.tsx — the Online orders page's parts, the same in every
// layout; each view file arranges them for its screen. Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { Check, Clock, MapPin, Phone, ShoppingBag, Truck, UtensilsCrossed, Inbox, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal } from "@fasolya/ui/components/Modal";
import { Panel } from "@fasolya/ui/components/Panel";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { StatusPill } from "@fasolya/ui/components/StatusPill";
import { AnimatedNumber } from "@fasolya/ui/components/AnimatedNumber";
import { formatMoney, formatNumber, isolate, type Language } from "@fasolya/ui/i18n";
import type { OrderType, WaitingOrder } from "@fasolya/services/online-orders";
import { pickText } from "@fasolya/services/text";
import { errorKey, type OnlineOrdersState } from "./online-orders.logic.ts";
import styles from "./online-orders.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: OnlineOrdersState; touch: boolean };
const PAGE = "online-orders";
const TYPE_ICON: Record<OrderType, typeof Truck> = { delivery: Truck, takeaway: ShoppingBag, on_site: UtensilsCrossed };

const money = (s: OnlineOrdersState, language: Language) => (n: number) => formatMoney(n, s.currency.code, s.currency.decimals, language);

/** The urgency colour of an order: calm, then orange in its last 10 minutes, red in its last 5. */
const tone = (left: number) => (left > 10 ? "calm" : left > 5 ? "soon" : "late");

/** The time pill: calm while there is time, orange in the last 10 minutes, red in the last 5 (it expires at 30). */
function TimeLeft({ t, s, o }: { t: T; s: OnlineOrdersState; o: WaitingOrder }) {
  const left = s.minutesLeft(o);
  if (left > 10) return <span className={styles.meta}><Icon icon={Clock} />{t("waited", { n: s.minutesWaiting(o) })}</span>;
  return <StatusPill tone={left > 5 ? "highlight" : "danger"} label={t("expires_in", { n: left })} />;
}

/** How the order reaches the customer (its icon), inside a ring that fills as its 30 minutes pass and turns orange,
 *  then red, so the oldest stands out (the bright look, 2026-11-27). It moves on every 5 seconds by a sliver too small to
 *  see jump, so it needs no animation of its own. */
const RING = 2 * Math.PI * 22;
function TimeRing({ t, s, o }: { t: T; s: OnlineOrdersState; o: WaitingOrder }) {
  const TypeIcon = TYPE_ICON[o.orderType];
  return (
    <span className={styles.ring}>
      <svg viewBox="0 0 52 52" className={styles.ringSvg} aria-hidden>
        <circle cx="26" cy="26" r="22" className={styles.ringTrack} />
        <circle cx="26" cy="26" r="22" className={`${styles.ringFill} ${styles[tone(s.minutesLeft(o))]}`} strokeDasharray={RING}
          strokeDashoffset={RING * (1 - s.usedShare(o))} transform="rotate(-90 26 26)" />
      </svg>
      <Icon icon={TypeIcon} label={t(`type.${o.orderType}`)} />
    </span>
  );
}

/** The waiting orders, oldest first. Tapping one opens it. */
export const typeIcon = (type: OrderType) => TYPE_ICON[type];

export function OrderList({ t, language, s, current }: P & { current: string | null }) {
  const m = money(s, language);
  return (
    <Panel page={PAGE} id="waiting" t={t} title={t("waiting_title")}
      actions={s.orders.length > 0 && <span className={styles.count}>{formatNumber(s.orders.length, language)}</span>}>
      {s.loading && <div className={styles.rows}>{[0, 1, 2].map((i) => <Skeleton key={i} height={64} radius={12} />)}</div>}
      {s.loadError && (
        <div className={styles.empty} role="alert">
          <p>{t(s.loadError)}</p>
          <Button onClick={s.retry} data-help="retry">{t("try_again")}</Button>
        </div>
      )}
      {!s.loading && !s.loadError && s.orders.length === 0 && (
        <div className={styles.empty}><Icon icon={Inbox} /><p>{t("empty")}</p></div>
      )}
      <div className={styles.rows}>
        <AnimatePresence mode="popLayout" initial={false}>
          {s.orders.map((o, i) => {
            return (
              <ListRow key={o.orderGroup} fresh={s.fresh.has(o.orderGroup)} index={i}>
                <button type="button" className={styles.order} aria-pressed={current === o.orderGroup} data-help="pick"
                  onClick={() => s.pick(o.orderGroup)}>
                  <TimeRing t={t} s={s} o={o} />
                  <span className={styles.orderText}>
                    <strong>{isolate(o.customerName)}</strong>
                    <span className={styles.meta}>
                      {t("items", { n: o.lines.reduce((n, l) => n + l.quantity, 0) })} · <span className="numeric">{m(s.totalOf(o))}</span>
                    </span>
                  </span>
                  <TimeLeft t={t} s={s} o={o} />
                </button>
              </ListRow>
            );
          })}
        </AnimatePresence>
      </div>
    </Panel>
  );
}

/** Next to the customer's name: how the order reaches them (and the table), and a button to call them. */
export function OrderHead({ t, o }: { t: T; o: WaitingOrder }) {
  return (
    <span className={styles.head}>
      <StatusPill tone="primary" label={o.table ? `${t(`type.${o.orderType}`)}, ${t("table", { place: t("place"), n: o.table })}` : t(`type.${o.orderType}`)} />
      {o.phone && (
        <a className={styles.call} href={`tel:${o.phone.replace(/\s/g, "")}`} data-help="call" aria-label={t("call", { phone: o.phone })}>
          <Icon icon={Phone} /><span dir="ltr">{o.phone}</span>
        </a>
      )}
    </span>
  );
}

/** One order: when it expires, where it goes, and its lines; a line can be unticked with a reason. On the phone the
 *  sheet's title holds only the name, so the order's head comes first here (withHead). */
export function OrderInfo({ t, language, s, o, touch, withHead = false }: P & { o: WaitingOrder; withHead?: boolean }) {
  const m = money(s, language);
  const problem = s.problem?.group === o.orderGroup ? s.problem.code : null;
  return (
    <div className={styles.detail}>
      <div className={styles.pills}>
        {withHead && <OrderHead t={t} o={o} />}
        <TimeLeft t={t} s={s} o={o} />
      </div>
      {o.address && <p className={styles.address}><Icon icon={MapPin} />{isolate(o.address)}</p>}
      <div className={styles.lines}>
        {o.lines.map((l) => {
          const ticked = s.isTicked(o, l.id);
          return (
            <div key={l.id} className={[styles.line, !ticked && styles.off].filter(Boolean).join(" ")}>
              <button type="button" className={styles.tick} aria-pressed={ticked} data-help="line"
                aria-label={t(ticked ? "untick" : "tick", { item: pickText(l.product, language) })} onClick={() => s.toggleLine(o.orderGroup, l.id)}>
                <span className={styles.box}>{ticked && <Icon icon={Check} />}</span>
                <span className={styles.lineText}>
                  <span><strong className={styles.qty}>{formatNumber(l.quantity, language)}×</strong> {isolate(pickText(l.product, language))}</span>
                  {l.note && <span className={styles.note}>{isolate(l.note)}</span>}
                </span>
                <span className={`numeric ${styles.price}`}>{m(l.priceShown * l.quantity)}</span>
              </button>
              <Reveal show={!ticked} gap={8}>
                <Input className={styles.reason} touch={touch} label={t("line_reason")} value={s.linesOf(o)[l.id] ?? ""}
                  maxLength={500} onChange={(e) => s.setLineReason(o.orderGroup, l.id, e.target.value)} />
              </Reveal>
            </div>
          );
        })}
      </div>
      <Reveal show={!!problem} gap={16}>
        <div className={styles.problem} role="alert"><Icon icon={TriangleAlert} />
          <span>{problem && t(errorKey(problem))}{problem === "PRICE_CHANGED" && <> {t("price_changed_hint")}</>}</span></div>
      </Reveal>
    </div>
  );
}

/** The order's answer: the total of the ticked items, large like the bottom of a bill; then Approve, wide and plain to
 *  see, and Reject, quiet and set apart, so a tap in a rush never rejects by mistake (it also asks for a reason first). */
export function OrderActions({ t, language, s, o, touch }: P & { o: WaitingOrder }) {
  const m = money(s, language);
  const busy = s.busy === o.orderGroup;
  const none = s.allUnticked(o);
  const some = !none && o.lines.some((l) => !s.isTicked(o, l.id));
  return (
    <div className={styles.actions}>
      <div className={styles.totalRow}>
        <span className={styles.totalLabel}>{t("total")}<small>{t("items", { n: formatNumber(s.countOf(o), language) })}</small></span>
        <span className={styles.totalBig}><AnimatedNumber value={s.totalOf(o)} format={m} /></span>
      </div>
      <div className={styles.answer}>
        <Button variant="quietDanger" touch={touch} disabled={busy} data-help="reject"
          onClick={(e) => s.openReject(o.orderGroup, e.currentTarget.getBoundingClientRect())}>{t("reject")}</Button>
        <Button variant={none ? "danger" : "primary"} touch className={styles.approve} loading={busy} data-help="approve"
          onClick={() => s.approve(o)}>
          {none ? t("reject_unticked") : some ? t("approve_some") : t("approve")}
        </Button>
      </div>
    </div>
  );
}

const QUICK = ["quick.closed", "quick.busy", "quick.out", "quick.far"];

/** Rejecting the whole order: the reason the customer will see, typed or picked from the common ones. */
export function RejectModal({ t, s, touch }: Omit<P, "language">) {
  const o = s.orders.find((x) => x.orderGroup === s.rejecting?.group);
  return (
    <Modal open={s.rejecting !== null} onClose={s.closeReject} title={t("reject.title", { name: o?.customerName ?? "" })}
      icon={TriangleAlert} tone="danger" context={t("title")} closeLabel={t("close")} origin={s.rejecting?.from}
      footer={<>
        <Button touch={touch} onClick={s.closeReject} data-help="reject-cancel">{t("cancel")}</Button>
        <Button variant="danger" touch={touch} loading={s.busy === s.rejecting?.group} disabled={!s.rejectReason.trim()}
          data-help="reject-confirm" onClick={s.rejectAll}>{t("reject")}</Button>
      </>}>
      <p className={styles.muted}>{t("reject.text")}</p>
      <div className={styles.quick}>
        {QUICK.map((q) => (
          <button key={q} type="button" className={styles.chip} aria-pressed={s.rejectReason === t(q)} data-help="quick-reason"
            onClick={() => s.setRejectReason(t(q))}>{t(q)}</button>
        ))}
      </div>
      <Input label={t("reject.reason")} touch={touch} value={s.rejectReason} maxLength={500}
        onChange={(e) => s.setRejectReason(e.target.value)} />
      <Reveal show={!!s.problem && s.problem.group === s.rejecting?.group}>
        <p className={styles.problemText} role="alert">{s.problem && t(errorKey(s.problem.code))}</p>
      </Reveal>
    </Modal>
  );
}
