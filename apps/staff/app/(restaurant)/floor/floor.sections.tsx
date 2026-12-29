// apps/staff/app/(restaurant)/floor/floor.sections.tsx — the Floor page's parts, as designed in parked/apple-design/ (owner,
// 2026-11-27); each view arranges them: the filter and the two actions in the top bar, the tables and takeaway bills as
// small white tiles on the page's grey (a coloured dot and the state, the bill's total), the legend under them, the chosen
// table in the details column (what its bill holds, Edit and Open bill), and the table window (ADD AND CHANGE IN A
// WINDOW). Props in, callbacks out; no data access.
import { businessZone } from "@fasolya/services/zone";
import { useViewOnly } from "@fasolya/ui/view-only";
import { AnimatePresence } from "motion/react";
import { Armchair, ArrowRightLeft, HandCoins, Pencil, Plus, ShoppingBag, Trash2, TriangleAlert } from "lucide-react";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { Switch } from "@fasolya/ui/components/Switch";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { elapsed, formatDateTime, formatMoney, formatNumber, formatQuantity, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import { errorKey, tileKey, type FloorState, type Tile } from "./floor.logic.ts";
import styles from "./floor.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { SearchField as SharedSearch } from "@fasolya/ui/components/SearchField";
import { useTapKey } from "@fasolya/ui/allowed";

type T = (key: string, vars?: Record<string, string | number>) => string;
type P = { t: T; language: Language; s: FloorState; touch: boolean };

// a tile's state, as the playground colours it: closed for repair, wants the bill, open, reserved later today, or free
const stateOf = (x: Tile) => (x.kind === "table" && !x.place.available ? "closed" : x.bill?.billRequestedAt ? "bill"
  : x.bill ? "busy" : x.kind === "table" && x.booking ? "reserved" : "free");
// times in the business's own time zone (zone.ts), wherever the device is
const clock = (d: Date, language: Language) => formatDateTime(d, language, businessZone(),
  { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
const nameOf = (x: Tile, t: T, language: Language) => (x.kind === "table"
  ? t("table", { n: `${formatNumber(x.place.number, language)}${x.place.label ? ` ${x.place.label}` : ""}` })
  : t("takeaway_bill", { n: String(x.bill.id) }));   // a bill number is an id, written as Kitchen writes it: no thousands comma

/** How long a bill is open, as the playground writes it: "38 min", "1 h 10", and past a day "2 d 6 h" (shared elapsed). */
export const openFor = (min: number, t: T, language: Language) => elapsed(min, t, language);

/** The search in the top bar: a table by its number or label, a takeaway by its number. */
export function SearchField({ t, s }: Pick<P, "t" | "s">) {
  return (
    <SharedSearch label={t("search")} value={s.search} onChange={s.setSearch} width={160} fold />
  );
}

/** All, open, free and wants bill in the top bar, each with its count. */
export function FilterStrip({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  const tiles = (["all", "busy", "free", "bill"] as const).map((f) => ({ id: f, label: t(`filter.${f}`), count: formatNumber(s.counts[f], language) }));
  return <TileStrip label={t("filter.label")} data-help="floor-filter" tiles={tiles} selected={s.filter} onPick={(id) => s.setFilter(id as typeof s.filter)} />;
}

/** Add table and Takeaway, small in the top bar (large screen, tablet); on the phone they sit in the bar under the thumb. */
export function FloorActions({ t, s, touch, bar = false }: Pick<P, "t" | "s" | "touch"> & { bar?: boolean }) {
  const iconSize = touch ? 18 : 14;
  return (
    <div className={touch && !bar ? styles.actionsTouch : styles.actions}>
      <Button touch={touch} className={touch ? undefined : styles.small} data-help="table-add"
        onClick={(e) => s.openTable(null, e.currentTarget.getBoundingClientRect())}><Icon icon={Plus} size={iconSize} />{t("table.add")}</Button>
      <Button variant="primary" touch={touch} className={touch ? undefined : styles.small} data-help="takeaway" loading={s.opening === "takeaway"}
        onClick={() => void s.takeaway()}><Icon icon={ShoppingBag} size={iconSize} />{t("takeaway")}</Button>
    </div>
  );
}

function TileCard({ t, language, s, x, phone }: Omit<P, "touch"> & { x: Tile; phone: boolean }) {
  const money = (n: number) => (s.base ? formatMoney(n, s.base.code, language) : "");
  const state = stateOf(x);
  const chosen = !phone && s.selected && tileKey(s.selected) === tileKey(x);
  const opening = s.opening === (x.kind === "table" ? x.place.id : -1);
  return (
    // a tap shows the table on the side (large screen, tablet); on the phone it opens its bill, as in the playground
    <button type="button" className={[styles.tile, styles[state], chosen && styles.chosen].filter(Boolean).join(" ")} data-help="table"
      aria-pressed={phone ? undefined : !!chosen} aria-busy={opening} disabled={phone && (state === "closed" || opening)}
      onClick={() => (phone ? void s.tap(x) : s.select(x))}>
      <span className={styles.number}>
        {x.kind === "table" ? `${formatNumber(x.place.number, language)}${x.place.label ? ` ${x.place.label}` : ""}` : <Icon icon={ShoppingBag} size={18} />}
      </span>
      <span className={styles.state}><i className={styles.dot} />
        {state === "closed" ? t("state.closed") : state === "bill" ? t("state.bill") : x.bill ? openFor(s.minutesOpen(x.bill), t, language)
          : state === "reserved" && x.kind === "table" && x.booking ? t("reserved_at", { time: clock(x.booking.at, language) }) : t("state.free")}
      </span>
      {/* a takeaway is told apart by its number, the same one Kitchen's ticket shows (owner, 2026-12-06) */}
      {x.kind === "takeaway" && <span className={styles.kind}>{t("takeaway_bill", { n: String(x.bill.id) })}</span>}
      {x.bill && <span className={`numeric ${styles.money}`}>{money(x.bill.finalTotal)}</span>}
    </button>
  );
}

/** The tables and the open takeaway bills, as small tiles; the section's name and count over them. */
export function TileGrid({ t, language, s, touch, phone = false }: P & { phone?: boolean }) {
  const noTables = useTapKey("empty.all", "table-add");
  if (s.loadError) return (
    <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError)}</p>
      {retryHelps(s.loadError) && <Button touch={touch} data-help="obvious" onClick={s.retry}>{t("retry")}</Button>}</div>
  );
  if (s.loading) return <div className={styles.grid}>{[0, 1, 2, 3, 4, 5].map((i) => <Skeleton key={i} height={92} radius={12} />)}</div>;
  if (s.tiles.length === 0) return <div className={styles.empty}><Icon icon={Armchair} /><p>{t(s.filter === "all" ? noTables : `empty.${s.filter}`)}</p></div>;
  return (
    <>
      <div className={styles.area}>{t("tables_count", { n: formatNumber(s.tiles.length, language) })}</div>
      <div className={styles.grid}>
        <AnimatePresence mode="popLayout" initial={false}>
          {s.tiles.map((x, i) => (
            <ListRow key={tileKey(x)} index={i}><TileCard t={t} language={language} s={s} x={x} phone={phone} /></ListRow>
          ))}
        </AnimatePresence>
      </div>
    </>
  );
}

/** The colours' meaning, and what all open bills hold together (under the tiles, large screen and tablet). */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return (
    <div className={styles.legend}>
      {(["busy", "free", "bill", "reserved", "closed"] as const).map((k) => <span key={k} className={`${styles.state} ${styles[k]}`}><i className={styles.dot} />{t(`legend.${k}`)}</span>)}
      <span className={styles.legendTotal}>{t("legend.open_bills", { amount: s.base ? formatMoney(s.openBills, s.base.code, language) : "" })}</span>
    </div>
  );
}

/** The chosen table in the details column, as designed: its state and its name; now (opened when and how long, the
 *  waiter, how many items, what is paid); the kitchen (what is cooking, what is ready); the total; Edit and Open bill. */
export function TableDetail({ t, language, s, touch }: P) {
  const x = s.selected;
  const money = (n: number) => (s.base ? formatMoney(n, s.base.code, language) : "");
  if (!x) return <aside className={styles.detail}><div className={styles.empty}><Icon icon={Armchair} /><p>{t("selected.none")}</p></div></aside>;
  const state = stateOf(x);
  const b = x.bill;
  const d = s.detail;
  const opening = s.opening === (x.kind === "table" ? x.place.id : -1);
  const waiter = d?.waiter ? (d.waiter.name ?? t("owner")) : null;
  const items = d ? d.lines.reduce((n, l) => n + l.quantity, 0) : 0;
  // the opening time in the business's own time zone (zone.ts)
  const at = (date: Date) => clock(date, language);
  const dishes = (done: boolean) => (d?.lines ?? []).filter((l) => l.isDone === done)
    .map((l) => `${pickText(l.name, language)}${l.quantity !== 1 ? ` ×${formatQuantity(l.quantity, language)}` : ""}`).join(", ");
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {/* the line above the name says its state ("Open"), never the waiter, who has a row of their own under Now (owner, 2026-12-07) */}
        <span className={styles.headSub}>{state === "closed" ? t("state.closed") : b ? t(x.kind === "takeaway" ? "takeaway" : "filter.busy")
          : state === "reserved" && x.kind === "table" && x.booking ? t("reserved_at", { time: at(x.booking.at) }) : t("state.free")}</span>
        <b className={styles.headTitle}>{nameOf(x, t, language)}</b>
      </div>
      <div className={styles.lines}>
        <div className={styles.sec}>{t("now")}</div>
        {b ? (
          <>
            <div className={styles.row}>{t("opened")}<span className="numeric">{`${at(b.createdAt)} · ${openFor(s.minutesOpen(b), t, language)}`}</span></div>
            {waiter && <div className={styles.row}>{t("waiter")}<span>{waiter}</span></div>}
            <div className={styles.row}>{t("items")}<span className="numeric">{d ? formatQuantity(items, language) : s.detailError ? "—" : "…"}</span></div>
            {b.billRequestedAt && <div className={styles.row}>{t("state.bill")}<span className="numeric">{at(b.billRequestedAt)}</span></div>}
            {b.paid > 0 && <div className={styles.row}>{t("paid")}<span className="numeric">{money(b.paid)}</span></div>}
            {!d && s.detailError && (
              <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.detailError)}</p>
                {retryHelps(s.detailError) && <Button touch={touch} data-help="obvious" onClick={s.retryDetail}>{t("retry")}</Button>}</div>
            )}
          </>
        ) : x.kind === "table" && x.booking ? (
          <>
            <div className={styles.row}>{t("booked_for")}<span className="numeric">{at(x.booking.at)}</span></div>
            {x.booking.people !== null && <div className={styles.row}>{t("guests")}<span className="numeric">{formatNumber(x.booking.people, language)}</span></div>}
          </>
        ) : <div className={styles.row}>{t(state === "closed" ? "detail.closed" : "detail.free")}</div>}
        {d && d.lines.length > 0 && (
          <>
            <div className={styles.sec}>{t("kitchen")}</div>
            {dishes(false) && <div className={styles.row}><span className={`${styles.badge} ${styles.cooking}`}>{t("cooking")}</span><span className={styles.dishes}>{dishes(false)}</span></div>}
            {dishes(true) && <div className={styles.row}><span className={`${styles.badge} ${styles.ready}`}>{t("ready")}</span><span className={styles.dishes}>{dishes(true)}</span></div>}
          </>
        )}
      </div>
      {b && <div className={styles.tot}>
        {b.paid > 0 && <div><span>{t("left")}</span><span className="numeric">{money(Math.max(0, b.finalTotal - b.paid))}</span></div>}
        <div className={styles.big}><span>{t("total")}</span><span className="numeric">{money(b.finalTotal)}</span></div></div>}
      <div className={styles.acts}>
        {b && <Button touch={touch} data-help="bill-ask" disabled={s.busy} aria-pressed={!!b.billRequestedAt} onClick={() => s.requestBill(b)}>
          <Icon icon={HandCoins} />{t(b.billRequestedAt ? "bill_unask" : "bill_ask")}</Button>}
        {b && x.kind === "table" && <Button touch={touch} data-help="bill-move"
          disabled={s.busy || s.freePlaces.length === 0} title={s.freePlaces.length === 0 ? t("move_none") : undefined}
          onClick={(e) => s.openMove(b, x.place, e.currentTarget.getBoundingClientRect())}><Icon icon={ArrowRightLeft} />{t("move")}</Button>}
        {x.kind === "table" && (
          <Button touch={touch} data-help="table-edit" onClick={(e) => s.openTable(x.place, e.currentTarget.getBoundingClientRect())}>
            <Icon icon={Pencil} />{t("table.edit")}</Button>
        )}
        <Button variant="primary" touch={touch} data-help="open-bill" disabled={state === "closed"} loading={opening}
          onClick={() => void s.tap(x)}>{t("open_bill")}</Button>
      </div>
    </aside>
  );
}

/** The table window: its number and label, open for guests or closed for repair, and Remove. */
export function TableWindow({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  const f = s.form;
  const shown = useLast(f);
  return (
    <Modal frozen={s.frozen} help={null} open={f !== null} onClose={s.closeTable} title={t(shown?.place ? "table.edit" : "table.add")} icon={Armchair} context={t("title")}
      closeLabel={t("close")} origin={f?.from}
      footer={<div className={styles.windowActions}>
        {shown?.place && <Button variant="quietDanger" touch={touch} data-help="table-remove" disabled={s.busy} onClick={() => s.saveTable(true)}>
          <Icon icon={Trash2} />{t("remove")}</Button>}
        <Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.saveTable()}>
          {t(shown?.place ? "save" : "table.add")}</Button>
      </div>}>
      {shown && (
        <div className={styles.form}>
          <div className={styles.pair}>
            <Input label={t("field.number")} touch={touch} inputMode="numeric" dir="ltr" value={shown.number} onChange={(e) => s.setField("number", e.target.value)} />
            <Input label={t("field.label")} touch={touch} maxLength={10} value={shown.label} onChange={(e) => s.setField("label", e.target.value)} />
          </div>
          <p className={styles.hint}>{t("field.label_hint")}</p>
          {shown.place && <Switch on={shown.available} label={t("field.available")} touch={touch} data-help="table-available"
            onChange={(on) => s.setField("available", on)} />}
          {shown.place && <p className={styles.hint}>{t(shown.available ? "field.available_on" : "field.available_off")}</p>}
          <Reveal show={!!s.problem} gap={16}>
            <p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.problem ? t(errorKey(s.problem)) : ""}</p>
          </Reveal>
        </div>
      )}
    </Modal>
  );
}

/** The Move window: the free tables as small tiles; a tap moves the bill there with everything on it (move_bill). */
export function MoveWindow({ t, language, s, touch }: Omit<P, "touch"> & { touch: boolean }) {
  const viewOnly = useViewOnly();   // a hybrid business on its cloud address changes nothing (shared/ui/view-only.ts)
  const m = s.move;
  const from = useLast(m ? m.place.number : null);
  return (
    <Modal help={null} open={m !== null} onClose={s.closeMove} title={t("move_title", { n: from === null ? "" : formatNumber(from, language) })} icon={ArrowRightLeft}
      context={t("title")} closeLabel={t("close")} origin={m?.from}>
      <div className={styles.form}>
        <p className={styles.hint}>{t("move_hint")}</p>
        {s.freePlaces.length === 0 ? <p className={styles.hint}>{t("move_none")}</p> : (
          <div className={styles.moveGrid}>
            {s.freePlaces.map((p) => (
              <button key={p.id} type="button" className={`${styles.tile} ${styles.free}`} data-help="move-to" disabled={viewOnly || s.busy}
                onClick={() => void s.moveTo(p)}>
                <span className={styles.number}>{`${formatNumber(p.number, language)}${p.label ? ` ${p.label}` : ""}`}</span>
                <span className={styles.state}><i className={styles.dot} />{t("state.free")}</span>
              </button>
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
