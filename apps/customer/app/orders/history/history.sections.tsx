// apps/customer/app/orders/history/history.sections.tsx — History's parts, as the Fresh layout draws them: the places as
// one grouped list (logo, name, how many visits and the last, the total spent), and the chosen place's visits (when, how,
// each dish and price, the bill's total) with Order again. Props in, callbacks out; no data access.
import { Clock } from "lucide-react";
import { Button } from "../../ui.tsx";   // the shared Button, 48px tall under a finger (ui.tsx)
import type { Language } from "@fasolya/ui/i18n";
import { Empty, Failure, Loading, Logo, PageFailure } from "../../ui.tsx";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { dayTime, money, word } from "../../format.ts";
import type { T } from "../../customer-shell.tsx";
import type { HistoryState } from "./history.logic.ts";
import ui from "../../ui.module.css";
import styles from "./history.module.css";

export type ViewProps = { t: T; rtl: boolean; lang: Language; s: HistoryState };

export function PlaceList({ t, lang, s, large }: Omit<ViewProps, "rtl"> & { large: boolean }) {
  if (s.error && !s.places.length) return <PageFailure text={t(s.error)} onRetry={s.retry} t={t} />;
  if (s.loading) return <Loading t={t} />;
  if (!s.places.length) return <Empty icon={Clock} title={t("none.title")} line={t("none.line")} />;
  return (
    <div className={ui.stack}>
      <h2 className={ui.area}>{s.places.length === 1 ? t("one_place") : t("n_places", { n: s.places.length })}</h2>
      <div className={`${ui.inset} ${ui.list} ${styles.places}`}>
        {s.places.map((p) => (
          <button key={p.place.id} type="button" className={`${ui.row} ${large && s.place?.place.id === p.place.id ? ui.sel : ""}`} data-help="visit-place"
            onClick={() => s.choose(p.place.id)}>
            <Logo id={p.place.id} name={p.place.name} />
            <div className={ui.grow}>{p.place.name}<div className={ui.sub}>{t(p.visits.length > 1 ? "visits" : "visit", { n: p.visits.length })} · {t("last", { when: dayTime(p.last, lang) })}</div></div>
            <span className={`${ui.amt} ${ui.sub}`}>{money(p.spent, p.place.currency, lang)}</span>
          </button>
        ))}
      </div>
      {/* the next 20 could not load: said here with Try again, in place of More (owner, 2026-12-07) */}
      <Reveal show={!!s.moreError}>{s.moreError && <Failure text={t(s.moreError)} onRetry={s.more} t={t} />}</Reveal>
      {s.hasMore && !s.moreError && <div className={styles.more}><Button data-help="more" loading={s.moreBusy} onClick={s.more}>{t("more")}</Button></div>}
    </div>
  );
}

export function PlaceVisits({ t, lang, s }: Omit<ViewProps, "rtl">) {
  const p = s.place;
  if (!p) return <div className={ui.lines}><Empty icon={Clock} title={t("none.title")} line={t("none.line")} /></div>;
  const c = p.place.currency;
  return (
    <>
      <div className={ui.head}><div className={ui.sub}>{t("n_visits", { n: p.visits.length })}</div><b>{p.place.name}</b></div>
      <div className={ui.lines}>
        {p.visits.map((v) => (
          <section key={v.idReservation}>
            <div className={ui.sec}>{dayTime(v.closedAt, lang)} · {t(`kind.${v.type}`)}{v.table ? ` · ${t("table", { n: v.table })}` : ""}</div>
            {v.lines.map((l, n) => (
              <div key={n} className={ui.row}><span className={ui.qty}>{l.quantity}</span><span className={ui.grow}>{word(l.product, lang)}</span>
                <span className={ui.amt}>{money(l.quantity * l.price, c, lang)}</span></div>
            ))}
            <div className={ui.row}><span className={`${ui.grow} ${ui.sub}`}>#{v.idReservation}</span><b className={ui.amt}>{money(v.total, c, lang)}</b></div>
          </section>
        ))}
      </div>
      <div className={ui.acts}><Button variant="primary" data-help="order-again" onClick={() => s.again(p.place.slug)}>{t("order_again")}</Button></div>
    </>
  );
}
