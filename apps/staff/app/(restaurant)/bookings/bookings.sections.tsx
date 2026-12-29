// apps/staff/app/(restaurant)/bookings/bookings.sections.tsx — the Bookings page's parts and windows, as designed in
// parked/apple-design/studio.html (owner, 2026-11-27): Today / Tomorrow / Later and + Booking at the end of the top bar; the
// day's bookings as the shared Table (Time, Name with the phone under it, Table, People, and its status and Deposit
// badges; the earliest first, 50 at a time), on the tablet and phone a list; "4 of 4 bookings · 8 people still to come"
// under it; the booking picked in the detail column (people, table, phone, deposit, note; Cancel, Edit, Deposit and Arrived
// while it waits); and the windows (a booking, its deposit, they arrived, cancel). Props in, callbacks out; no data access.
import { businessZone } from "@fasolya/services/zone";
import { AnimatePresence } from "motion/react";
import { Ban, Banknote, CalendarDays, CalendarPlus, ChevronLeft, ChevronRight, CreditCard, Landmark, Plus, TriangleAlert, Wallet, Armchair } from "lucide-react";
import { AmountPad } from "@fasolya/ui/components/AmountPad";
import { Button } from "@fasolya/ui/components/Button";
import { Choice } from "@fasolya/ui/components/Choice";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatDateTime, formatMoney, formatNumber, isolate, type Language } from "@fasolya/ui/i18n";
import type { Booking, BookingDay } from "@fasolya/services/bookings";
import { errorKey, type BookingsState } from "./bookings.logic.ts";
import styles from "./bookings.module.css";
import { retryHelps } from "@fasolya/services/errors";
import { BackLink } from "@fasolya/ui/components/BackLink";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: BookingsState; touch: boolean };

// times in the business's own time zone (zone.ts), wherever the device is
const zone = () => businessZone();
const time = (d: Date, language: Language) => formatDateTime(d, language, zone(), { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
const dayTime = (d: Date, language: Language, day: BookingDay) =>
  formatDateTime(d, language, zone(), day === "later" ? { weekday: "short", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23" }
    : { hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
const who = (t: T, b: Booking) => b.name || b.phone || t("no_name");
const tone = (b: Booking) => (b.status === "pending" ? styles.badgeWait : b.status === "arrived" ? styles.badgeOn : styles.badgeOff);
const METHODS = [{ id: "cash" as const, icon: Banknote }, { id: "card" as const, icon: CreditCard }, { id: "transfer" as const, icon: Landmark }];

/** Today / Tomorrow / Later, as Apple's segmented switch. */
export function DayStrip({ t, s }: Pick<P, "t" | "s">) {
  return <TileStrip label={t("day.label")} data-help="day" tiles={(["today", "tomorrow", "later"] as const).map((d) => ({ id: d, label: t(`day.${d}`) }))}
    selected={s.day} onPick={(id) => s.setDay(id as BookingDay)} />;
}

/** + Booking: small, at the end of the top bar (the phone: under the large title). */
export function AddBooking({ t, s, touch = false }: Pick<P, "t" | "s"> & { touch?: boolean }) {
  return <Button variant="primary" touch={touch} className={touch ? undefined : styles.small} data-help="booking-add" onClick={(e) => s.open({ kind: "booking", booking: null }, e.currentTarget.getBoundingClientRect())}>
    <Icon icon={Plus} size={touch ? 18 : 14} />{t("add_short")}</Button>;
}

const columns = (t: T): Column[] => [{ id: "when", label: t("col.time"), sortable: true }, { id: "name", label: t("col.name"), sortable: true },
  // Table before People: an end-aligned number right before a start-aligned word glued their headings together (2026-12-07)
  { id: "place", label: t("col.table"), sortable: true }, { id: "people", label: t("col.people"), end: true, sortable: true }, { id: "state", label: "" }];
function Badges({ t, b }: { t: T; b: Booking }) {
  return <><span className={`${styles.badge} ${tone(b)}`}>{t(`status.${b.status}`)}</span>{b.deposit > 0 && <span className={`${styles.badge} ${styles.badgeDeposit}`}>{t("deposit")}</span>}</>;
}
function Failed({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.loadError ?? "error.UNKNOWN")}</p>
    {retryHelps(s.loadError) && <Button touch={touch} data-help="obvious" onClick={s.retry}>{t("retry")}</Button>}</div>;
}
const empty = (t: T) => <div className={styles.empty}><Icon icon={CalendarDays} /><p>{t("empty")}</p></div>;
const faded = (b: Booking) => (b.status === "cancelled" || b.status === "no_show" ? styles.faded : "");

/** The large screen: the day's bookings in the shared Table, as designed. */
export function BookingTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} s={s} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={s.paging} empty={!s.loading && s.rows.length === 0 && empty(t)}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={5}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.rows.map((b) => (
        <tr key={b.id} className={faded(b)} data-help="booking" aria-selected={s.current?.id === b.id} tabIndex={0} onClick={() => s.pick(b.id)}
          onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(b.id); } }}>
          <td className="numeric"><b className={styles.cellName}>{dayTime(b.at, language, s.day)}</b></td>
          <td>{isolate(who(t, b))}{b.name && b.phone && <div className={styles.subCell}><bdi dir="ltr">{b.phone}</bdi></div>}</td>
          <td>{b.placeNumber === null ? <span className={styles.subCell}>{t("not_chosen")}</span> : t("table_n", { n: formatNumber(b.placeNumber, language) })}</td>
          <td className={`numeric ${styles.r}`}>{b.people === null ? "—" : formatNumber(b.people, language)}</td>
          <td><span className={styles.badges}><Badges t={t} b={b} /></span></td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same bookings as one rounded list, its sort and "4 of 4" above it. */
export function BookingList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Failed t={t} s={s} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  if (!s.loading && s.rows.length === 0) return empty(t);   // nothing to show: the message alone, centred in the page's part (STRICT SCREEN RULES 23)
  return (
    <>
      <div className={styles.listHead}>
        <SortPicker t={t} columns={columns(t)} sort={s.sort} onSort={s.setSort} />
        {s.paging.total > 0 && <span className={styles.listCount}>{loadedOf(t, language, s.paging)}</span>}
      </div>
      <div className={styles.inset}>
        {s.loading && [0, 1].map((i) => <div key={i} className={styles.insetRow}><Skeleton height={20} radius={6} /></div>)}
        <AnimatePresence mode="popLayout" initial={false}>
          {s.rows.map((b, i) => (
            <ListRow key={b.id} index={i}>
              <button type="button" className={`${styles.insetRow} ${chosen && s.current?.id === b.id ? styles.sel : ""} ${faded(b)}`} data-help="booking"
                aria-pressed={chosen ? s.current?.id === b.id : undefined} onClick={() => s.pick(b.id)}>
                <span className={styles.rowText}><span>{isolate(who(t, b))}</span>
                  <span className={styles.subCell}>{dayTime(b.at, language, s.day)} · {b.placeNumber === null ? t("not_chosen") : t("table_n", { n: formatNumber(b.placeNumber, language) })}</span>
                  <span className={styles.badges}><Badges t={t} b={b} /></span></span>
                <span className={`numeric ${styles.amount}`}>{b.people === null ? "" : formatNumber(b.people, language)}</span>
                <span className={styles.chev}><Icon icon={Next} size={16} /></span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <PageEnd t={t} language={language} paging={s.paging} />
    </>
  );
}

/** Under the table: how many are loaded of how many, and the people the day's waiting bookings bring. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}><span>{t("legend", { n: loadedOf(t, language, s.paging), people: t("people_n", { n: formatNumber(s.toCome, language) }) })}</span></div>;
}

/** The booking picked, in the detail column (on the phone, its own screen with Back). */
export function BookingDetail({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const b = s.current;
  if (!b) return <aside className={styles.detail}>{!s.loading && <div className={styles.empty}><Icon icon={CalendarDays} /><p>{t("pick")}</p></div>}</aside>;
  const money = (n: number) => (s.base ? formatMoney(n, s.base.code, language) : formatNumber(n, language));
  const line = (k: string, v: React.ReactNode) => <div className={styles.line}><span className={styles.key}>{k}</span><b>{v}</b></div>;
  const pend = b.status === "pending";
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <BackLink className={styles.back} rtl={back.rtl} label={t("title")} data-help="back" onClick={() => s.pick(null)} />}
        <span className={styles.headSub}>{dayTime(b.at, language, "later")} · {t(`status.${b.status}`)}</span>
        <b className={styles.headTitle}>{isolate(who(t, b))}</b>
      </div>
      <div className={styles.lines}>
        {line(t("col.people"), b.people === null ? "—" : formatNumber(b.people, language))}
        {line(t("col.table"), b.placeNumber === null ? t("on_the_day") : t("table_n", { n: formatNumber(b.placeNumber, language) }))}
        {line(t("phone"), b.phone ? <bdi dir="ltr">{b.phone}</bdi> : "—")}
        {line(t("deposit"), b.deposit > 0 ? money(b.deposit) : t("none"))}
        {b.note && <div className={styles.line}><span className={styles.subCell}>{isolate(b.note)}</span></div>}
      </div>
      {pend && (
        <div className={styles.acts}>
          <Button variant="danger" touch={touch} data-help="booking-cancel" onClick={(e) => s.open({ kind: "cancel", booking: b }, e.currentTarget.getBoundingClientRect())}>{t("cancel")}</Button>
          <Button touch={touch} data-help="booking-edit" onClick={(e) => s.open({ kind: "booking", booking: b }, e.currentTarget.getBoundingClientRect())}>{t("edit")}</Button>
          {b.deposit === 0 && <Button touch={touch} data-help="booking-deposit" onClick={(e) => s.open({ kind: "deposit", booking: b }, e.currentTarget.getBoundingClientRect())}>{t("deposit")}</Button>}
          <Button variant="primary" touch={touch} data-help="booking-arrived" onClick={(e) => s.open({ kind: "arrived", booking: b }, e.currentTarget.getBoundingClientRect())}>{t("arrived")}</Button>
        </div>
      )}
    </aside>
  );
}

function Problem({ t, code }: { t: T; code: string | null }) {
  return <Reveal show={!!code} gap={12}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{code ? t(errorKey(code)) : ""}</p></Reveal>;
}

/** The tables to choose from, as chips that wrap; `none` adds the no-table chip first, named by `noneKey`: "Chosen when they
 *  arrive" while booking, "No table" once they are here (owner, 2026-12-07: "when they arrive" made no sense at arrival). */
function Tables({ t, language, s, touch, none, noneKey = "on_the_day" }: Pick<P, "t" | "language" | "s" | "touch"> & { none: boolean; noneKey?: string }) {
  const pick = (id: number | null) => s.setForm("idPlace", id);
  return (
    <>
      <div className={styles.chips} role="radiogroup" aria-label={t("col.table")}>
        {none && <button type="button" role="radio" aria-checked={s.form.idPlace === null} data-help="table-pick"
          className={`${styles.chip} ${s.form.idPlace === null ? styles.chipOn : ""}`} onClick={() => pick(null)}>{t(noneKey)}</button>}
        {s.places.filter((p) => p.available).map((p) => (
          <button key={p.id} type="button" role="radio" aria-checked={s.form.idPlace === p.id} data-help="table-pick"
            className={`${styles.chip} ${s.form.idPlace === p.id ? styles.chipOn : ""}`} onClick={() => pick(p.id)}>{t("table_n", { n: formatNumber(p.number, language) })}</button>
        ))}
      </div>
      {s.setupError && s.places.length === 0 && (
        <div className={styles.warn} role="alert"><Icon icon={TriangleAlert} size={18} /><span>{t(s.setupError)}</span>
          {retryHelps(s.setupError) && <Button touch={touch} data-help="obvious" onClick={s.retrySetup}>{t("retry")}</Button>}</div>
      )}
    </>
  );
}

export function BookingWindows({ t, language, s, touch }: P) {
  const w = s.win;
  const bw = w?.kind === "booking" ? w : null;
  const bwShow = useLast(bw);
  const depShow = useLast(w?.kind === "deposit" ? w : null);
  const arrShow = useLast(w?.kind === "arrived" ? w : null);
  const canShow = useLast(w?.kind === "cancel" ? w : null);
  return (
    <>
      <Modal frozen={s.frozen} help={null} open={!!bw} onClose={s.close} title={bwShow?.booking ? t("edit_title") : t("new_title")} icon={CalendarPlus} context={t("title")} closeLabel={t("close")}
        origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="obvious" onClick={() => void s.saveBooking()}>{t(bwShow?.booking ? "save" : "book_it")}</Button>}>
        <div className={styles.form}>
          <div className={styles.pair}>
            <Input label={t("date")} type="date" touch={touch} value={s.form.date} onChange={(e) => s.setForm("date", e.target.value)} />
            <Input label={t("time")} type="time" touch={touch} value={s.form.time} onChange={(e) => s.setForm("time", e.target.value)} />
          </div>
          <div className={styles.pair}>
            <Input label={t("name")} touch={touch} maxLength={200} value={s.form.name} onChange={(e) => s.setForm("name", e.target.value)} />
            <Input label={t("phone")} touch={touch} dir="ltr" inputMode="tel" maxLength={30} value={s.form.phone} onChange={(e) => s.setForm("phone", e.target.value)} />
          </div>
          <Choice label={t("col.people")} value={s.form.people} data-help="booking-people" touch={touch} fill onPick={(v) => s.setForm("people", v)}
            options={[1, 2, 3, 4, 5, 6, 7, 8].map((n) => ({ id: n, label: n === 8 ? "8+" : formatNumber(n, language) }))} />
          <Reveal show={s.form.people >= 8}>
            <Input label={t("how_many")} touch={touch} inputMode="numeric" dir="ltr" value={s.form.morePeople} onChange={(e) => s.setForm("morePeople", e.target.value)} />
          </Reveal>
          <span className={styles.label}>{t("table_or_day")}</span>
          <Tables t={t} language={language} s={s} touch={touch} none />
          <Input label={t("note")} touch={touch} maxLength={500} value={s.form.note} onChange={(e) => s.setForm("note", e.target.value)} />
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal frozen={s.frozen} help={null} open={w?.kind === "deposit"} onClose={s.close} title={t("deposit")} icon={Wallet} context={depShow?.booking ? who(t, depShow.booking) : t("title")} closeLabel={t("close")}
        origin={s.origin} wide
        footer={<Button variant="primary" touch={touch} loading={s.busy} disabled={!s.base} data-help="deposit-save" onClick={() => void s.saveDeposit()}>{t("take_deposit")}</Button>}>
        {s.base ? (
          <div className={styles.wrap}><div className={styles.grid2}>
            <div className={styles.form}>
              <Choice label={t("paid_by")} value={s.form.method} data-help="deposit-method" touch={touch} fill onPick={(v) => s.setForm("method", v)}
                options={METHODS.map((m) => ({ id: m.id, label: t(`method.${m.id}`), icon: m.icon }))} />
              <p className={styles.hint}>{t("deposit_hint")}</p>
              <Problem t={t} code={s.problem} />
            </div>
            <AmountPad value={s.form.amount} onChange={(v) => s.setForm("amount", v)} label={t("deposit")} currency={s.base.code}
              eraseLabel={t("erase")} touch={touch} />
          </div></div>
        ) : s.setupError ? (
          <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(s.setupError)}</p>
            {retryHelps(s.setupError) && <Button touch={touch} data-help="obvious" onClick={s.retrySetup}>{t("retry")}</Button>}</div>
        ) : <Skeleton height={160} radius={12} />}
      </Modal>

      <Modal frozen={s.frozen} help={null} open={w?.kind === "arrived"} onClose={s.close} title={t("arrived_title")} icon={Armchair} context={arrShow?.booking ? who(t, arrShow.booking) : t("title")} closeLabel={t("close")}
        origin={s.origin}
        footer={<Button variant="primary" touch={touch} loading={s.busy} data-help="arrived-save" onClick={() => void s.saveArrived()}>{t("seat_them")}</Button>}>
        <div className={styles.form}>
          <span className={styles.label}>{t("seat_at")}</span>
          <Tables t={t} language={language} s={s} touch={touch} none={arrShow?.booking.idPlace === null} noneKey="no_table" />
          <p className={styles.hint}>{t(arrShow?.booking.idPlace === null ? "arrived_hint_none" : "arrived_hint")}</p>
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>

      <Modal frozen={s.frozen} help={null} open={w?.kind === "cancel"} onClose={s.close} tone="danger" title={t("cancel_title")} icon={Ban} context={canShow?.booking ? who(t, canShow.booking) : t("title")} closeLabel={t("close")}
        origin={s.origin}
        footer={<Button variant="danger" touch={touch} loading={s.busy} data-help="cancel-save" onClick={() => void s.saveCancel()}>{t("cancel_title")}</Button>}>
        <div className={styles.form}>
          <Choice label={t("what_happened")} value={s.form.status} data-help="cancel-kind" touch={touch} fill onPick={(v) => s.setForm("status", v)}
            options={[{ id: "cancelled", label: t("status.cancelled") }, { id: "no_show", label: t("status.no_show") }]} />
          <Input label={t("note")} touch={touch} maxLength={500} value={s.form.note} onChange={(e) => s.setForm("note", e.target.value)} />
          {canShow?.booking.billOpen && <p className={styles.warn}><Icon icon={TriangleAlert} size={18} />{t("cancel_deposit")}</p>}
          <Problem t={t} code={s.problem} />
        </div>
      </Modal>
    </>
  );
}
