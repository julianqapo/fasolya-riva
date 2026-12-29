// apps/staff/app/(shared)/history/history.sections.tsx — the Reservation history page's parts (owner, 2026-12-13): All /
// Unpaid / Paid, the name search, Scan and Filters in the top bar; every closed bill as the shared Table (Date, Where, Who joined, Total;
// newest first, 50 at a time), on the tablet and phone a list; the bill picked in the detail column, read only: when, where,
// who joined, every item, every money row (payments, change, debts, debts paid, write-offs, money back, tips); and the Filters
// window (the days, the final total's range, a dish); the Scan window (a customer's History QR code, read with jsQR: Safari
// has no built-in QR reader, owner's choice 2026-12-13) and the line "Only bill #…" it leaves. Props in, callbacks out.
import { businessZone } from "@fasolya/services/zone";
import { AnimatePresence } from "motion/react";
import { useEffect, useRef } from "react";
import jsQR from "jsqr";
import { openCamera } from "@fasolya/ui/camera";
import { Banknote, ChevronLeft, ChevronRight, ClipboardList as History, HandCoins, ScanLine, SlidersHorizontal, TriangleAlert, UtensilsCrossed, WifiOff, type LucideIcon } from "lucide-react";
import type { BillMoney as Money } from "@fasolya/services/bills";
import { Button } from "@fasolya/ui/components/Button";
import { Icon } from "@fasolya/ui/components/Icon";
import { Input } from "@fasolya/ui/components/Input";
import { ListRow } from "@fasolya/ui/components/ListRow";
import { Modal } from "@fasolya/ui/components/Modal";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Select } from "@fasolya/ui/components/Select";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { TileStrip } from "@fasolya/ui/components/TileStrip";
import { loadedOf, PageEnd, SortPicker, Table, type Column } from "@fasolya/ui/components/Table";
import { formatDateTime, formatMoney, formatNumber, formatQuantity, isolate, type Language } from "@fasolya/ui/i18n";
import { pickText } from "@fasolya/services/text";
import type { HistoryBill, HistoryStatus } from "@fasolya/services/history";
import { retryHelps } from "@fasolya/services/errors";
import { BackLink } from "@fasolya/ui/components/BackLink";
import { SearchField } from "@fasolya/ui/components/SearchField";
import { errorKey, type HistoryState } from "./history.logic.ts";
import styles from "./history.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;
export type P = { t: T; language: Language; s: HistoryState; touch: boolean };

// times in the business's own time zone (zone.ts), wherever the device is
const when = (d: Date, language: Language) => formatDateTime(d, language, businessZone(),
  { day: "numeric", month: "short", year: "numeric", hour: "2-digit", minute: "2-digit", hourCycle: "h23" });
// a table's number and its letters; no table = takeaway, as on every page (isTakeaway); a delivery keeps its own word
const where = (t: T, language: Language, b: HistoryBill) => (b.placeNumber
  ? t("table_n", { n: `${formatNumber(b.placeNumber, language)}${b.placeCharacters ? ` ${b.placeCharacters}` : ""}` })
  : t(`type.${b.orderType === "on_site" ? "takeaway" : b.orderType}`));
const money = (s: HistoryState, n: number, language: Language) => (s.base ? formatMoney(n, s.base.code, language) : formatNumber(n, language));
/** Who joined: the app guests' nicknames, then the names on its debts, each once; empty words when nobody, never a blank. */
const who = (t: T, s: HistoryState, b: HistoryBill) => {
  const names = [...new Set([...(s.guestsOf(b.id) ?? []).map((n) => n ?? t("guests.deleted")), ...b.debtors])];
  return names.length ? names.map(isolate).join(", ") : s.guestsOf(b.id) ? t("guests.none") : "—";
};
/** Which group a money row belongs to: what was paid (payments, change, money back, tips) or what was left unpaid (debts, what
 *  came off them, debts paid later, write-offs). Why two groups: in one list a debt and a payment looked the same. */
const DEBT_KINDS = ["debt", "debt_payment", "debt_write_off", "write_off"];
const isDebt = (m: Money) => !m.isChange && DEBT_KINDS.includes(m.type);
/** A group's title with its coloured icon: orange items, green payments, raspberry debts, so each is told apart at a glance. */
function GroupHead({ icon, label, tone }: { icon: LucideIcon; label: string; tone: "items" | "paid" | "debt" }) {
  return <div className={`${styles.groupHead} ${styles[tone]}`}><span className={styles.groupIcon}><Icon icon={icon} size={14} /></span>{label}</div>;
}

/** Unpaid (a debt still owed) or paid: the word under the total. Every bill here is closed (0311). */
const state = (b: HistoryBill) => (b.owed > 0 ? "owed" : "paid");

/** All / Unpaid / Paid, as Apple's segmented switch. */
export function StatusStrip({ t, s }: Pick<P, "t" | "s">) {
  return <TileStrip label={t("status.label")} data-help="status" tiles={(["all", "unpaid", "paid"] as const).map((p) => ({ id: p, label: t(`status.${p}`) }))}
    selected={s.status} onPick={(id) => s.setStatus(id as HistoryStatus)} />;
}
/** The name search: a guest's nickname, or a name on a debt. */
export function NameSearch({ t, s, wide = false }: Pick<P, "t" | "s"> & { wide?: boolean }) {
  return <SearchField label={t("search")} value={s.search} onChange={s.setSearch} width={170} wide={wide} />;
}
/** Scan: opens the camera to read a customer's History QR code. */
export function ScanButton({ t, s, touch }: Pick<P, "t" | "s" | "touch">) {
  return <Button touch={touch} data-help="scan" onClick={s.openScan}><Icon icon={ScanLine} size={16} />{t("scan")}</Button>;
}
/** Filters: opens its window; says how many are on. */
export function FiltersButton({ t, s, touch, language }: Pick<P, "t" | "s" | "touch" | "language">) {
  return (
    <Button touch={touch} data-help="filters" onClick={(e) => s.openFilters(e.currentTarget.getBoundingClientRect())}>
      <Icon icon={SlidersHorizontal} size={16} />{s.filterCount ? t("filters_n", { n: formatNumber(s.filterCount, language) }) : t("filters")}
    </Button>
  );
}

const columns = (t: T): Column[] => [{ id: "date", label: t("col.date"), sortable: true }, { id: "where", label: t("col.where"), sortable: true },
  { id: "who", label: t("col.who") }, { id: "total", label: t("col.total"), end: true, sortable: true }];
function Failed({ t, text, retry, touch }: { t: T; text: string; retry: () => void; touch: boolean }) {
  return <div className={styles.empty} role="alert"><Icon icon={TriangleAlert} /><p>{t(text)}</p>
    {retryHelps(text) && <Button touch={touch} data-help="obvious" onClick={retry}>{t("retry")}</Button>}</div>;
}
const empty = (t: T, s: HistoryState) => <div className={styles.empty}><Icon icon={History} /><p>{t(s.bill !== null ? "empty_bill" : s.search.trim() || s.filterCount || s.status !== "all" ? "empty_filtered" : "empty")}</p></div>;
const paging = (t: T, s: HistoryState) => ({ ...s.paging, failed: s.paging.failed ? t(s.paging.failed) : null });
/** The total, and under it what is still owed on an unpaid bill. */
function Total({ t, s, b, language }: { t: T; s: HistoryState; b: HistoryBill; language: Language }) {
  const st = state(b);
  return <span className={styles.totalCell}><span className="numeric">{money(s, b.finalTotal, language)}</span>
    <span className={`${styles.subCell} ${st === "paid" ? "" : styles.owed}`}>{st === "paid" ? t("state.paid") : t("state.owed", { amount: money(s, b.owed, language) })}</span></span>;
}

/** After a scan: only that bill is listed, said with Show all, which lists every bill again. */
export function BillOnlyLine({ t, s, language, touch }: Pick<P, "t" | "s" | "language" | "touch">) {
  return <Reveal show={s.bill !== null}><div className={styles.note} role="status"><Icon icon={ScanLine} size={16} />
    <span className={styles.noteText}>{s.bill !== null ? t("only_bill", { n: formatNumber(s.bill, language) }) : ""}</span>
    <Button touch={touch} data-help="obvious" onClick={s.showAll}>{t("show_all")}</Button></div></Reveal>;
}

/** The line that says who joined with the app could not be read: on a hybrid shop PC with no internet, they need it. */
export function GuestsLine({ t, s }: Pick<P, "t" | "s">) {
  return <Reveal show={!!s.guestsLine}><p className={styles.note} role="status"><Icon icon={WifiOff} size={16} />{s.guestsLine ? t(s.guestsLine) : ""}</p></Reveal>;
}

/** The large screen: the bills in the shared Table. */
export function BillTable({ t, language, s }: Omit<P, "touch">) {
  if (s.loadError) return <Failed t={t} text={s.loadError} retry={s.retry} touch={false} />;
  return (
    <Table t={t} language={language} columns={columns(t)} sort={s.sort} onSort={s.setSort} paging={paging(t, s)} empty={!s.loading && s.rows.length === 0 && empty(t, s)}>
      {s.loading && [0, 1, 2].map((i) => <tr key={i}><td colSpan={4}><Skeleton height={20} radius={6} /></td></tr>)}
      {s.rows.map((b) => (
        <tr key={b.id} data-help="bill" aria-selected={s.current?.id === b.id} tabIndex={0} onClick={() => s.pick(b.id)}
          onKeyDown={(e) => { if (e.key === "Enter" || e.key === " ") { e.preventDefault(); s.pick(b.id); } }}>
          <td className="numeric">{when(b.openedAt, language)}</td>
          <td>{where(t, language, b)}</td>
          <td className={styles.whoCell}>{who(t, s, b)}</td>
          <td className={styles.r}><Total t={t} s={s} b={b} language={language} /></td>
        </tr>
      ))}
    </Table>
  );
}

/** The tablet and the phone: the same bills as one rounded list, its sort and "5 of 5" above it. */
export function BillList({ t, language, s, rtl, chosen = true }: Omit<P, "touch"> & { rtl: boolean; chosen?: boolean }) {
  if (s.loadError) return <Failed t={t} text={s.loadError} retry={s.retry} touch />;
  const Next = rtl ? ChevronLeft : ChevronRight;
  if (!s.loading && s.rows.length === 0) return empty(t, s);   // nothing to show: the message alone, centred (STRICT SCREEN RULES 23)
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
              <button type="button" className={`${styles.insetRow} ${chosen && s.current?.id === b.id ? styles.sel : ""}`} data-help="bill"
                aria-pressed={chosen ? s.current?.id === b.id : undefined} onClick={() => s.pick(b.id)}>
                <span className={styles.rowText}><b className={styles.cellName}>{where(t, language, b)}</b>
                  <span className={styles.subCell}>{when(b.openedAt, language)}</span>
                  <span className={styles.subCell}>{who(t, s, b)}</span></span>
                <Total t={t} s={s} b={b} language={language} />
                <span className={styles.chev}><Icon icon={Next} size={16} /></span>
              </button>
            </ListRow>
          ))}
        </AnimatePresence>
      </div>
      <PageEnd t={t} language={language} paging={paging(t, s)} />
    </>
  );
}

/** Under the table: how many are loaded of how many. */
export function Legend({ t, language, s }: Pick<P, "t" | "language" | "s">) {
  return <div className={styles.legend}>{!s.loadError && <span>{t("legend", { n: loadedOf(t, language, s.paging) })}</span>}</div>;
}

/** The bill picked, read only, in the detail column (on the phone, its own screen with Back): when and where, who joined, its
 *  items and total, and every money row. */
export function BillDetailPart({ t, language, s, touch, back }: P & { back?: { rtl: boolean } }) {
  const c = s.current;
  if (!c) return <aside className={styles.detail}>{!s.loading && <div className={styles.empty}><Icon icon={History} /><p>{t("pick")}</p></div>}</aside>;
  const d = s.detail?.id === c.id ? s.detail : null;
  const amount = (n: number, cur = d?.base) => (cur ? formatMoney(n, cur.code, language) : formatNumber(n, language));
  const guests = s.guestsOf(c.id);
  const people = [...(guests ?? []), ...c.debtors.filter((n) => !(guests ?? []).includes(n))];
  return (
    <aside className={styles.detail}>
      <div className={styles.head}>
        {back && <BackLink className={styles.back} rtl={back.rtl} label={t("title")} data-help="back" onClick={() => s.pick(null)} />}
        <span className={styles.headSub}>{where(t, language, c)} · {t("bill_n", { n: formatNumber(c.id, language) })}</span>
        <b className={styles.headTitle}>{when(c.openedAt, language)}</b>
        <span className={styles.headSub}>{c.closedAt ? t("closed_at", { at: when(c.closedAt, language) }) : ""}</span>
      </div>
      <div className={styles.lines}>
        <div className={styles.sec}>{t("who")}</div>
        {/* the app guests, then the customers with a debt on it, each once: the same names as its row in the list */}
        {people.map((n, i) => <div key={i} className={styles.line}><span>{n === null ? t("guests.deleted") : isolate(n)}</span></div>)}
        {guests === null && (s.guestsLine ? <div className={styles.line}><span className={styles.subCell}>{t(s.guestsLine)}</span></div>
          : <div className={styles.line}><Skeleton height={20} radius={6} /></div>)}
        {guests !== null && people.length === 0 && <div className={styles.line}><span className={styles.subCell}>{t("guests.none")}</span></div>}
        {s.detailError && !d && <Failed t={t} text={s.detailError} retry={s.retryDetail} touch={touch} />}
        {!d && !s.detailError && [0, 1, 2].map((i) => <div key={i} className={styles.line}><Skeleton height={20} radius={6} /></div>)}
        {d && <>
          <GroupHead icon={UtensilsCrossed} label={t("items")} tone="items" />
          {d.lines.length === 0 && <div className={styles.line}><span className={styles.subCell}>{t("no_items")}</span></div>}
          {d.lines.map((l) => (
            <div key={l.id} className={`${styles.line} ${styles.items}`}><span>{formatQuantity(l.quantity, language)} × {isolate(pickText(l.name, language))}</span>
              <span className="numeric">{amount(l.total)}</span></div>
          ))}
          {d.discount && <div className={styles.line}><span className={styles.subCell}>{t("discount")}</span><span className="numeric"><bdi dir="ltr">{`−${amount(d.total - d.finalTotal)}`}</bdi></span></div>}
          <div className={styles.line}><b>{t("col.total")}</b><b className="numeric">{amount(d.finalTotal)}</b></div>
          {(["paid", "debt"] as const).map((tone) => {
            const rows = d.money.filter((m) => !m.isReversal && isDebt(m) === (tone === "debt"));
            return rows.length === 0 ? null : (
              <div key={tone}>
                <GroupHead icon={tone === "debt" ? HandCoins : Banknote} label={t(tone === "debt" ? "debts" : "payments")} tone={tone} />
                {rows.map((m) => {
                  // change, money back, overpayment returned and what came off a debt lower the group's sum: they carry a minus
                  const off = m.isChange || m.type === "refund" || (m.type === "debt" && m.amount < 0) || (m.type === "overpayment" && m.amount < 0);
                  const kindKey = m.isChange ? "change" : m.type === "debt" && m.amount < 0 ? "debt_off"
                    : m.type === "overpayment" && m.amount < 0 ? "overpayment_back" : m.type;
                  return (
                    <div key={m.id} className={`${styles.line} ${styles[tone]} ${m.cancelled ? styles.faded : ""}`}>
                      <span className={styles.rowText}><span>{t(`kind.${kindKey}`)}{m.cancelled && <> <span className={styles.badgeOff}>{t("cancelled")}</span></>}</span>
                        <span className={styles.subCell}>{[m.method && t(`method.${m.method}`), m.customer?.name && isolate(m.customer.name), m.type === "overpayment" && m.note, when(m.createdAt, language)].filter(Boolean).join(" · ")}</span></span>
                      <span className={`numeric ${styles.amountTone}`}><bdi dir="ltr">{`${off ? "−" : ""}${amount(Math.abs(m.amount), m.currency)}`}</bdi></span>
                    </div>
                  );
                })}
              </div>
            );
          })}
          {d.money.filter((m) => !m.isReversal).length === 0 && <div className={styles.line}><span className={styles.subCell}>{t("no_money")}</span></div>}
          <div className={styles.line}><b>{t(state(c) === "paid" ? "state.paid" : "still_owed")}</b>{state(c) !== "paid" && <b className="numeric">{amount(c.owed)}</b>}</div>
        </>}
      </div>
    </aside>
  );
}

/** The Filters window: the first and last day, the final total from and to, a dish; Show filters the list, Clear empties it. */
export function FiltersWindow({ t, language, s, touch }: P) {
  const dishes = [...s.dishes].sort((a, b) => pickText(a.name, language).localeCompare(pickText(b.name, language), language))
    .map((p) => ({ value: String(p.id), label: pickText(p.name, language) }));
  return (
    <Modal help={null} open={s.win} onClose={s.closeFilters} title={t("filters")} icon={SlidersHorizontal}
      context={t("title")} closeLabel={t("close")} origin={s.origin}
      footer={<>
        <Button touch={touch} data-help="obvious" onClick={s.resetDraft}>{t("clear")}</Button>
        <Button variant="primary" touch={touch} data-help="filters-show" onClick={s.apply}>{t("show")}</Button>
      </>}>
      <div className={styles.form}>
        <div className={styles.pair}>
          <Input label={t("from")} type="date" dir="ltr" touch={touch} value={s.draft.from} onChange={(e) => s.setDraft("from", e.target.value)} />
          <Input label={t("to")} type="date" dir="ltr" touch={touch} value={s.draft.to} onChange={(e) => s.setDraft("to", e.target.value)} />
        </div>
        <div className={styles.pair}>
          <Input label={t("total_from", { cur: s.base?.code ?? "" })} inputMode="decimal" maxLength={20} touch={touch}
            value={s.draft.amountFrom} onChange={(e) => s.setDraft("amountFrom", e.target.value)} />
          <Input label={t("total_to", { cur: s.base?.code ?? "" })} inputMode="decimal" maxLength={20} touch={touch}
            value={s.draft.amountTo} onChange={(e) => s.setDraft("amountTo", e.target.value)} />
        </div>
        <Select label={t("dish")} touch={touch} value={s.draft.idProduct} onChange={(e) => s.setDraft("idProduct", e.target.value)}
          options={[{ value: "", label: t("any_dish") }, ...dishes]} />
        <Reveal show={!!s.dishesError && s.dishes.length === 0} gap={8}>
          <div className={styles.note} role="alert"><span className={styles.noteText}>{s.dishesError ? t(s.dishesError) : ""}</span>
            {retryHelps(s.dishesError) && <Button touch={touch} data-help="obvious" onClick={s.retryDishes}>{t("retry")}</Button>}</div>
        </Reveal>
        <Reveal show={!!s.problem} gap={12}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.problem ? t(errorKey(s.problem)) : ""}</p></Reveal>
      </div>
    </Modal>
  );
}

/** The Scan window: the camera, read four times a second with jsQR until a bill's QR code is found (history.logic.ts checks it is
 *  this business's); the camera is off as soon as the window closes (camera.ts). */
export function ScanWindow({ t, s, touch }: P) {
  const video = useRef<HTMLVideoElement>(null);
  const now = useRef(s); now.current = s;   // the camera loop reads the newest page state, never the one it started with
  useEffect(() => {
    if (!s.scanning) return;
    let live = true, timer: ReturnType<typeof setTimeout> | undefined;
    const canvas = document.createElement("canvas"), g = canvas.getContext("2d", { willReadFrequently: true });
    const camera = navigator.mediaDevices as MediaDevices | undefined;   // none on a page without https (the emergency page)
    const close = openCamera(camera && (() => camera.getUserMedia({ video: { facingMode: "environment" } })), async (stream) => {
      if (!video.current) return;
      video.current.srcObject = stream; await video.current.play().catch(() => {});
      const look = () => {
        const v = video.current;
        if (!live || !v) return;
        if (g && v.videoWidth) {
          const k = Math.min(1, 640 / v.videoWidth);   // a smaller picture reads as well and costs a slow tablet less
          canvas.width = Math.round(v.videoWidth * k); canvas.height = Math.round(v.videoHeight * k);
          g.drawImage(v, 0, 0, canvas.width, canvas.height);
          const found = jsQR(g.getImageData(0, 0, canvas.width, canvas.height).data, canvas.width, canvas.height, { inversionAttempts: "dontInvert" });
          if (found) now.current.scanned(found.data);
        }
        timer = setTimeout(look, 250);
      };
      look();
    }, () => now.current.cameraOff());
    return () => { live = false; clearTimeout(timer); close(); };
  }, [s.scanning]);
  return (
    <Modal help={null} open={s.scanning} onClose={s.closeScan} title={t("scan.title")} icon={ScanLine}
      context={t("title")} closeLabel={t("close")}
      footer={<Button touch={touch} data-help="obvious" onClick={s.closeScan}>{t("cancel")}</Button>}>
      <div className={styles.form}>
        <div className={`${styles.cam} ${s.scanProblem === "scan.blocked" ? styles.camOff : ""}`}>
          <video ref={video} playsInline muted />
          <div className={styles.aim} />
        </div>
        <p className={styles.camLine}>{t("scan.line")}</p>
        <Reveal show={!!s.scanProblem}><p className={styles.error} role="alert"><Icon icon={TriangleAlert} />{s.scanProblem ? t(s.scanProblem) : ""}</p></Reveal>
      </div>
    </Modal>
  );
}
