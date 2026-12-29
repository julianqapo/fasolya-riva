// apps/customer/app/orders/history/history.sections.tsx — History's parts (owner, 2026-12-13): All / Unpaid / Paid and the days
// as chips; every closed bill as one list, newest first (the place, when, how, the total, and "You owe" when the customer still
// owes on it); the chosen bill (each dish and price, the total, the customer's own debt only) with QR code and Order again; the
// QR window (staff scan it on Reservation History to find this bill) and the days window. Props in, callbacks out; no data access.
import { CalendarDays, Clock, HandCoins, QrCode as QrIcon } from "lucide-react";
import { Icon } from "@fasolya/ui/components/Icon";
import { Button, Empty, Failure, Loading, Logo, PageFailure } from "../../ui.tsx";   // the shared Button, 48px tall under a finger (ui.tsx)
import type { Language } from "@fasolya/ui/i18n";
import { Input } from "@fasolya/ui/components/Input";
import { Modal, useLast } from "@fasolya/ui/components/Modal";
import { QrCode } from "@fasolya/ui/components/QrCode";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { billQrText } from "@fasolya/services/bill-qr";
import { day as dayOf, dayTime, money, word } from "../../format.ts";
import type { T } from "../../customer-shell.tsx";
import { visitKey, type HistoryState } from "./history.logic.ts";
import ui from "../../ui.module.css";
import styles from "./history.module.css";

export type ViewProps = { t: T; rtl: boolean; lang: Language; s: HistoryState };

/** All / Unpaid / Paid, then the days: chips that wrap, kept pinned above the scrolling list as on Places. */
export function HistoryChips({ t, lang, s }: Omit<ViewProps, "rtl">) {
  const day = (d: string) => dayOf(`${d}T12:00:00`, lang);   // midday, so no time zone moves it to the day before
  const days = s.from || s.to ? `${s.from ? day(s.from) : "…"} – ${s.to ? day(s.to) : "…"}` : t("days");
  return (
    <div className={ui.chips}>
      {(["all", "unpaid", "paid"] as const).map((k) => (
        <button key={k} type="button" className={`${ui.chip} ${s.status === k ? ui.on : ""}`} data-help="status" aria-pressed={s.status === k}
          onClick={() => s.setStatus(k)}>{t(`status.${k}`)}</button>
      ))}
      <button type="button" className={`${ui.chip} ${s.from || s.to ? ui.on : ""}`} data-help="days" onClick={s.openDays}>
        <Icon icon={CalendarDays} size={14} />{days}</button>
    </div>
  );
}

export function VisitList({ t, lang, s, large }: Omit<ViewProps, "rtl"> & { large: boolean }) {
  if (s.error && !s.visits.length) return <PageFailure text={t(s.error)} code={s.error} onRetry={s.retry} t={t} />;
  if (s.loading) return <Loading t={t} />;
  if (!s.visits.length) return <Empty icon={Clock} title={t(s.filtered ? "none_filtered.title" : "none.title")} line={t(s.filtered ? "none_filtered.line" : "none.line")} />;
  return (
    <div className={`${ui.stack} ${styles.visits}`}>
      <div className={`${ui.inset} ${ui.list}`}>
        {s.visits.map((v) => (
          <button key={visitKey(v)} type="button" className={`${ui.row} ${styles.visit} ${large && s.visit && visitKey(s.visit) === visitKey(v) ? ui.sel : ""}`} data-help="visit"
            onClick={() => s.choose(v)}>
            <Logo id={v.place.id} name={v.place.name} />
            <div className={ui.grow}>{v.place.name}<div className={ui.sub}><span className={styles.keep}>{dayTime(v.closedAt, lang)}</span> · {t(`kind.${v.type}`)}</div></div>
            <span className={styles.end}><span className={ui.amt}>{money(v.total, v.place.currency, lang)}</span>
              {v.myOwed > 0 && <span className={`${ui.sub} ${styles.owe}`}>{t("you_owe", { amount: money(v.myOwed, v.place.currency, lang) })}</span>}</span>
          </button>
        ))}
      </div>
      {/* the next 20 could not load: said here with Try again, in place of More (owner, 2026-12-07) */}
      <Reveal show={!!s.moreError}>{s.moreError && <Failure text={t(s.moreError)} code={s.moreError} onRetry={s.more} t={t} />}</Reveal>
      {s.hasMore && !s.moreError && <div className={styles.more}><Button data-help="more" loading={s.moreBusy} onClick={s.more}>{t("more")}</Button></div>}
    </div>
  );
}

export function VisitDetail({ t, lang, s }: Omit<ViewProps, "rtl">) {
  const v = s.visit;
  if (!v) return <div className={ui.lines}><Empty icon={Clock} title={t("none.title")} line={t("none.line")} /></div>;
  const c = v.place.currency;
  return (
    <>
      <div className={ui.head}><div className={ui.sub}>{dayTime(v.closedAt, lang)} · {t(`kind.${v.type}`)}{v.table ? ` · ${t("table", { n: v.table })}` : ""}</div><b>{v.place.name}</b></div>
      <div className={ui.lines}>
        <section>
          <div className={ui.sec}>{t("dishes")}</div>
          {v.lines.map((l, n) => (
            <div key={n} className={ui.row}><span className={ui.qty}>{l.quantity}</span><span className={ui.grow}>{word(l.product, lang)}</span>
              <span className={ui.amt}>{money(l.quantity * l.price, c, lang)}</span></div>
          ))}
          <div className={ui.row}><span className={`${ui.grow} ${ui.sub}`}>{t("bill_n", { n: v.idReservation })}</span><b className={ui.amt}>{money(v.total, c, lang)}</b></div>
        </section>
        {/* only this customer's own debt on the bill, never another guest's (owner, 2026-12-13) */}
        {v.myDebt > 0 && <section>
          <div className={ui.sec}>{t("your_debt")}</div>
          <div className={ui.row}><span className={styles.oweIcon}><Icon icon={HandCoins} size={18} /></span><span className={ui.grow}>{t("debt")}</span><span className={ui.amt}>{money(v.myDebt, c, lang)}</span></div>
          <div className={ui.row}><span className={ui.grow}>{t(v.myOwed > 0 ? "still_owed" : "paid_off")}</span>
            {v.myOwed > 0 && <b className={`${ui.amt} ${styles.owe}`}>{money(v.myOwed, c, lang)}</b>}</div>
        </section>}
      </div>
      <div className={ui.acts}>
        <Button touch data-help="qr" onClick={s.openQr}><Icon icon={QrIcon} size={16} />{t("qr")}</Button>
        <Button touch variant="primary" data-help="order-again" onClick={() => s.again(v.place.slug)}>{t("order_again")}</Button>
      </div>
    </>
  );
}

/** The windows: the chosen bill's QR code, and the days. */
export function HistoryWindows({ t, lang, s }: Omit<ViewProps, "rtl">) {
  const v = s.visit;
  const shownV = useLast(v);
  return (
    <>
      <Modal open={s.win === "qr" && !!v} onClose={s.closeWin} title={t("qr")} icon={QrIcon} context={shownV?.place.name ?? t("title")} closeLabel={t("close")}
        help={null}>
        {shownV && <div className={`${ui.form} ${styles.qr}`}>
          <QrCode text={billQrText(shownV.place.slug, shownV.idReservation)} label={t("qr_label", { n: shownV.idReservation, place: shownV.place.name })} size={220} />
          <b>{t("bill_n", { n: shownV.idReservation })} · {money(shownV.total, shownV.place.currency, lang)}</b>
          <p className={`${ui.sub} ${ui.flush}`}>{t("qr_line")}</p>
        </div>}
      </Modal>
      <Modal open={s.win === "days"} onClose={s.closeWin} title={t("days")} icon={CalendarDays} context={t("title")} closeLabel={t("close")}
        help={null}
        footer={<><Button touch data-help="obvious" onClick={s.clearDays}>{t("clear")}</Button>
          <Button touch variant="primary" data-help="days-show" onClick={s.showDays}>{t("show")}</Button></>}>
        <div className={ui.form}>
          <Input touch label={t("from")} type="date" value={s.days.from} onChange={(e) => s.setDay("from", e.target.value)} />
          <Input touch label={t("to")} type="date" value={s.days.to} onChange={(e) => s.setDay("to", e.target.value)} />
          <Reveal show={!!s.daysProblem}><p className={`${ui.err} ${ui.flush}`} role="alert">{s.daysProblem ? t(s.daysProblem) : ""}</p></Reveal>
        </div>
      </Modal>
    </>
  );
}
