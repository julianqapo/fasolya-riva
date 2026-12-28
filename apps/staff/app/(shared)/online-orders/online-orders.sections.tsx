// apps/staff/app/(shared)/online-orders/online-orders.sections.tsx — the Online orders page's parts, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27); each view arranges them: All, Table, Takeaway and Delivery in the top
// bar; the waiting orders as one rounded list on the page's grey (how it comes, who, where, how long ago, the minutes left
// of its 30 and its total); the legend under them; and the chosen order in the detail column: where it goes and the phone,
// its dishes to tick or untick (an unticked one asks why), the total, Reject and Approve. Rejecting the whole order opens
// a window (RejectModal). A gift (GIFT WISH RULE) shows as its own row: a gift icon, "Gift from Lana", no countdown,
// and in its detail who gave it and that it goes on their bill. Props in, callbacks out; no data access.
import { AnimatePresence } from "motion/react";
import { Check, ChevronLeft, ChevronRight, Gift, Inbox, ShoppingBag, Truck, TriangleAlert, UtensilsCrossed } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { AnimatedNumber } from "@fasolya/ui/components/AnimatedNumber";
import { formatMoney, formatNumber, isolate, type Language } from "@fasolya/ui/i18n";
import type { OrderType, WaitingOrder } from "@fasolya/services/online-orders";
import { pickText } from "@fasolya/services/text";
import { errorKey, type OnlineOrdersState } from "./online-orders.logic.ts";
import styles from "./online-orders.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { BackLink } from "@fasolya/ui/components/BackLink";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: OnlineOrdersState; touch: boolean };
const TYPE_ICON: Record<OrderType, typeof Truck> = { delivery: Truck, takeaway: ShoppingBag, on_site: UtensilsCrossed };
export const typeIcon = (type: OrderType) => TYPE_ICON[type];
/** The order's icon and its name for a screen reader: a gift has its own. */
const iconOf = (o: WaitingOrder) => (o.gift ? Gift : TYPE_ICON[o.orderType]);
const kindOf = (t: T, o: WaitingOrder) => t(o.gift ? "type.gift" : `type.${o.orderType}`);

const money = (s: OnlineOrdersState, language: Language) => (n: number) => formatMoney(n, s.currency.code, language);
/** The customer's nickname, or "App customer" when they have none (staff never read names: CUSTOMER NAME READ RULE). */
const nameOf = (t: T, n: string) => n || t("approved.no_name");
/** A table, else a bill's number (a bill from a booking has no table: staff find it by number), else null. */
const spot = (t: T, language: Language, table: string | null, bill: number | null) =>
  table ? t("table", { place: t("place"), n: table }) : bill ? `${t("approved.col.bill")} #${formatNumber(bill, language)}` : null;
/** Where the order goes, in one short line: its table or bill, else its address, else how it comes. */
const where = (t: T, language: Language, o: WaitingOrder) => spot(t, language, o.table, o.idBill) ?? o.address ?? t(`type.${o.orderType}`);

/** A hybrid shop: each app dish the cloud approved that the shop PC's database then refused to put on a bill (the table paid
 *  in the second between). Staff add it by hand or call the customer; Open bill when it was meant for a table's bill. Grows
 *  in and out with Reveal; none on the cloud. */
export function ConflictCards({ t, language, s, touch }: P) {
  return (
    <Reveal show={s.conflicts.length > 0} gap={12}>
      <section className={styles.conflicts} aria-label={t("conflict.section")}>
        <h2 className={styles.sectionTitle}>{t("conflict.section")}</h2>
        {s.conflicts.map((c) => {
          const dish = pickText(c.product, language);
          const bill = c.idBill !== null ? ` · ${t("approved.col.bill")} #${formatNumber(c.idBill, language)}` : "";
          const place = c.place !== null ? t("table", { place: t("place"), n: formatNumber(c.place, language) }) : t(`type.${c.orderType}`);
          return (
            <article key={c.idPending} className={styles.conflict} role="alert">
              <span className={styles.conflictIcon}><Icon icon={TriangleAlert} size={18} /></span>
              <div className={styles.conflictText}>
                <b>{t("conflict.not_on_bill")}</b>
                <span>{t("conflict.call")}</span>
                <span>{t("conflict.dish", { n: formatNumber(c.quantity, language), dish: isolate(dish) })}{bill} · {place}</span>
              </div>
              {c.idBill !== null && (
                <div className={styles.conflictActions}>
                  <Button variant="primary" touch={touch} data-help="conflict-open" onClick={() => s.openBill(c.idBill!)}>{t("conflict.open")}</Button>
                </div>
              )}
            </article>
          );
        })}
      </section>
    </Reveal>
  );
}

/** All, at a table, takeaway and delivery, each with how many wait (at the end of the top bar, as designed). */
export function FilterStrip({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  const tiles = (["all", "on_site", "takeaway", "delivery"] as const).map((f) => ({ id: f, label: t(`filter.${f}`),
    count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="orders-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

/** The minutes left of the order's 30: orange, raspberry in its last 10 so the one about to expire stands out. */
function Left({ t, language, s, o }: Pick<P, "t" | "language" | "s"> & { o: WaitingOrder }) {
  const left = s.minutesLeft(o);
  if (left === null) return null;   // a gift has no 30-minute clock
  return <span className={`${styles.badge} ${left <= 10 ? styles.badgeLate : ""}`}>{t("left", { n: formatNumber(left, language) })}</span>;
}

/** The waiting orders, oldest first, in one rounded list; the chosen one filled (large screen, tablet). */
export function OrderList({ t, language, s, rtl, chosen, touch = false }: Omit<P, "touch"> & { rtl: boolean; chosen: string | null; touch?: boolean }) {
  const m = money(s, language);
  const Next = rtl ? ChevronLeft : ChevronRight;
  if (s.loading) return <div className={styles.inset}>{[0, 1, 2].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}</div>;
  if (s.loadError) return (
    <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
      {retryHelps(s.loadError) && <Button touch={touch} onClick={s.retry} data-help="obvious">{t("try_again")}</Button>}</div>
  );
  if (s.shown.length === 0) return <div className={styles.empty}><Icon icon={Inbox} /><p>{t(s.orders.length ? "empty.filter" : "empty")}</p></div>;
  return (
    <div className={styles.inset}>
      <AnimatePresence mode="popLayout" initial={false}>
        {s.shown.map((o, i) => (
          <ListRow key={o.orderGroup} fresh={s.fresh.has(o.orderGroup)} index={i}>
            <button type="button" className={`${styles.insetRow} ${chosen === o.orderGroup ? styles.sel : ""}`} data-help="pick"
              aria-pressed={chosen === null ? undefined : chosen === o.orderGroup} onClick={() => s.pick(o.orderGroup)}>
              <span className={styles.typeIcon}><Icon icon={iconOf(o)} size={18} label={kindOf(t, o)} /></span>
              <span className={styles.rowText}><span className={styles.name}>{isolate(nameOf(t, o.customerName))}</span>
                <span className={styles.subCell}>{o.gift && <>{t("gift.row", { name: nameOf(t, o.gift.from) })} · </>}{isolate(where(t, language, o))} · <span className={styles.nowrap}>{t("ago", { n: formatNumber(s.minutesWaiting(o), language) })}</span></span></span>
              <Left t={t} language={language} s={s} o={o} />
              <span className={`numeric ${styles.amount}`}>{m(s.totalOf(o))}</span>
              {chosen === null && <span className={styles.chev}><Icon icon={Next} size={16} /></span>}
            </button>
          </ListRow>
        ))}
      </AnimatePresence>
    </div>
  );
}

/** Under the list: how many wait, and that an order not answered in 30 minutes expires. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}><span>{t("legend", { n: formatNumber(s.orders.length, language) })}</span></div>;
}

/** The chosen order in the detail column (on the phone, its own screen with Back): how it comes, how long ago and the
 *  minutes left, its name; where it goes and the phone; the dishes to tick or untick (an unticked one asks why the
 *  customer will read); the total; Reject and Approve, or "Approve 2 of 3". */
export function OrderDetail({ t, language, s, touch, o, back }: P & { o: WaitingOrder | null; back?: { rtl: boolean } }) {
  const m = money(s, language);
  // nothing listed: the column stays empty, since "Pick an order" asks for what is not there (owner, 2026-12-07)
  // while loading the column stays empty: the list's placeholder shapes already say it loads, never a bare "Loading…"
  // (STRICT SCREEN RULES 23; owner, 2026-12-07); with nothing listed, "Pick an order" fades away too
  if (!o) return <aside className={styles.detail}><div aria-hidden={s.loading || s.shown.length === 0} className={`${styles.empty} ${!s.loading && s.shown.length > 0 ? "" : styles.quiet}`}><Icon icon={Inbox} /><p>{t("detail.none")}</p></div></aside>;
  const problem = s.problem?.group === o.orderGroup ? s.problem.code : null;
  const busy = s.busy === o.orderGroup;
  const ticked = o.lines.filter((l) => s.isTicked(o, l.id)).length;
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <BackLink className={styles.back} rtl={back.rtl} label={t("title")} data-help="back" onClick={() => s.pick(null)} />}
        <span className={styles.headSub}>{kindOf(t, o)} · {t("ago", { n: formatNumber(s.minutesWaiting(o), language) })}
          {s.minutesLeft(o) !== null && <> · {t("left", { n: formatNumber(s.minutesLeft(o)!, language) })}</>}</span>
        <b className={styles.headTitle}>{isolate(nameOf(t, o.customerName))}</b>
      </div>
      <div className={styles.lines}>
        {(o.table || o.idBill) && <div className={styles.row}>{t(o.gift ? "gift.to" : o.table ? "where.table" : "approved.col.bill")}
          <span>{isolate(spot(t, language, o.table, o.idBill)!)}</span></div>}
        {o.gift && <div className={styles.row}>{t("gift.from")}<span>{isolate([nameOf(t, o.gift.from), spot(t, language, o.gift.fromTable, o.gift.fromBill)].filter(Boolean).join(" · "))}</span></div>}
        {o.gift && <div className={styles.row}>{t("gift.paid_by")}<span>{isolate(t("gift.paid", { name: nameOf(t, o.gift.from) }))}</span></div>}
        {o.phone && <div className={styles.row}>{t("where.phone")}
          <a className={styles.call} href={`tel:${o.phone.replace(/\s/g, "")}`} data-help="call" aria-label={t("call", { phone: o.phone })}><bdi dir="ltr">{o.phone}</bdi></a></div>}
        {o.address && <div className={styles.row}>{t("where.address")}<span className={styles.address}>{isolate(o.address)}</span></div>}
        <div className={styles.sec}>{t("dishes")}</div>
        {o.lines.map((l) => {
          const on = s.isTicked(o, l.id);
          return (
            <div key={l.id} className={on ? undefined : styles.off}>
              <button type="button" className={styles.dish} aria-pressed={on} data-help="line"
                aria-label={t(on ? "untick" : "tick", { item: pickText(l.product, language) })} onClick={() => s.toggleLine(o.orderGroup, l.id)}>
                <span className={styles.box}>{on && <Icon icon={Check} size={14} />}</span>
                <span className={`numeric ${styles.qty}`}>{formatNumber(l.quantity, language)}</span>
                <span className={styles.rowText}><span>{isolate(pickText(l.product, language))}</span>
                  {l.note && <span className={styles.subCell}>{isolate(l.note)}</span>}</span>
                <span className={`numeric ${styles.amount}`}>{m(l.priceShown * l.quantity)}</span>
              </button>
              <Reveal show={!on} gap={0}>
                <div className={styles.reason}><Input touch={touch} label={t("line_reason")} value={s.linesOf(o)[l.id] ?? ""} maxLength={500}
                  onChange={(e) => s.setLineReason(o.orderGroup, l.id, e.target.value)} /></div>
              </Reveal>
            </div>
          );
        })}
        <Reveal show={!!problem} gap={0}>
          <div className={styles.problem} role="alert"><Icon icon={TriangleAlert} />
            <span>{problem && t(errorKey(problem))}{problem === "PRICE_CHANGED" && <> {t("price_changed_hint")}</>}</span></div>
        </Reveal>
      </div>
      <div className={styles.tot}><div className={styles.big}><span>{t("total")}</span><span className="numeric"><AnimatedNumber value={s.totalOf(o)} format={m} /></span></div></div>
      <div className={styles.acts}>
        <Button variant="quietDanger" touch={touch} disabled={busy} data-help="reject"
          onClick={(e) => s.openReject(o.orderGroup, e.currentTarget.getBoundingClientRect())}>{t("reject")}</Button>
        <Button variant={ticked === 0 ? "danger" : "primary"} touch={touch} loading={busy} data-help="approve" onClick={() => s.approve(o)}>
          {ticked === 0 ? t("reject_unticked") : ticked < o.lines.length
            ? t("approve_n", { n: formatNumber(ticked, language), of: formatNumber(o.lines.length, language) }) : t("approve")}
        </Button>
      </div>
    </aside>
  );
}

const QUICK = ["quick.closed", "quick.busy", "quick.out", "quick.far"];

/** Rejecting the whole order: the reason the customer will see, typed or picked from the common ones. */
export function RejectModal({ t, s, touch }: Omit<P, "language">) {
  const o = s.orders.find((x) => x.orderGroup === s.rejecting?.group) ?? null;
  const shown = useLast(o);
  return (
    <Modal help={null} open={s.rejecting !== null} onClose={s.closeReject} title={t("reject.title", { name: nameOf(t, shown?.customerName ?? "") })}
      icon={TriangleAlert} tone="danger" context={t("title")} closeLabel={t("close")} origin={s.rejecting?.from}
      footer={<>
        <Button touch={touch} onClick={s.closeReject} data-help="obvious">{t("cancel")}</Button>
        <Button variant="danger" touch={touch} loading={s.busy === s.rejecting?.group} disabled={!s.rejectReason.trim()}
          data-help="reject-confirm" onClick={s.rejectAll}>{t("reject")}</Button>
      </>}>
      <div className={styles.form}>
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
          <div className={styles.problem} role="alert"><Icon icon={TriangleAlert} size={18} /><span>{s.problem && t(errorKey(s.problem.code))}</span></div>
        </Reveal>
      </div>
    </Modal>
  );
}
