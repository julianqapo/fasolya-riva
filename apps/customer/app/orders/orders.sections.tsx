// apps/customer/app/orders/orders.sections.tsx — Orders' parts, as the Fresh layout draws them: each order on its way as
// a card (its place, step, what happens now, a five-part progress bar), and the chosen order's steps, dishes, total and
// its one action (Cancel order while it waits, otherwise Order again). Props in, callbacks out; no data access.
import Link from "next/link";
import { Check, ShoppingBag } from "lucide-react";
import { Icon } from "@fasolya/ui/components/Icon";
import { Reveal } from "@fasolya/ui/components/Reveal";
import { Button, Empty, Failure, Loading, PageFailure } from "../ui.tsx";   // the shared Button, 48px tall under a finger (ui.tsx)
import type { Language } from "@fasolya/ui/i18n";
import { LiveCard, nowText, STEPS } from "../live-parts.tsx";
import { money, word } from "../format.ts";
import type { T } from "../customer-shell.tsx";
import type { OrdersState } from "./orders.logic.ts";
import ui from "../ui.module.css";
import styles from "./orders.module.css";
import live from "../live.module.css";

export type ViewProps = { t: T; rtl: boolean; lang: Language; s: OrdersState };
export function OrderList({ t, s, large }: { t: T; s: OrdersState; large: boolean }) {
  if (s.error && !s.items.length) return <PageFailure text={t(s.error)} code={s.error} onRetry={s.retry} t={t} />;
  if (s.loading) return <Loading t={t} shape="cards" count={3} />;
  // nothing at all: the empty state straight in the page's body, centred as on every page (inside the list it sat at the top)
  if (!s.items.length) return <Empty icon={ShoppingBag} title={t("none.title")} line={t("none.line")} />;
  // on its way first, as designed; a cancelled or refused order stays a day under its own heading, so its reason is seen
  const on = s.items.filter((i) => !i.ended), ended = s.items.filter((i) => i.ended);
  const card = (i: OrdersState["items"][number]) => <LiveCard key={i.key} t={t} i={i} selected={large && s.item?.key === i.key} onOpen={() => s.choose(i.key)} />;
  return (
    <div className={`${ui.list} ${ui.cards}`}>
      <Reveal show={!!s.error && s.items.length > 0}>{s.error && <Failure text={t(s.error)} code={s.error} onRetry={s.retry} t={t} />}</Reveal>
      {on.length ? <>
        <h2 className={ui.area}>{t("on_its_way")}</h2>
        <div className={`${live.lives} ${styles.grid}`}>{on.map(card)}</div>
      </> : <>   {/* only orders that ended today: a short line under its own title (STRICT SCREEN RULES 20), so they stay in view */}
        <h2 className={ui.area}>{t("on_its_way")}</h2>
        <p className={ui.note}>{t("none.title")}</p>
      </>}
      {ended.length > 0 && <>
        <h2 className={ui.area}>{t("ended_today")}</h2>
        <div className={`${live.lives} ${styles.grid}`}>{ended.map(card)}</div>
      </>}
      {/* as designed: with nothing on its way the empty state itself says where finished orders are, so the link line
          shows only under orders on their way, never twice */}
      {on.length > 0 && <p className={ui.note}>{t("finished_in")} <Link href="/orders/history" data-help="history-link">{t("tab.history")}</Link>.</p>}
    </div>
  );
}

export function OrderDetail({ t, lang, s }: Omit<ViewProps, "rtl">) {
  const i = s.item;
  if (!i) return <div className={ui.lines}><Empty icon={ShoppingBag} title={t("none.title")} line={t("none.line")} /></div>;
  const c = i.place?.currency ?? { code: "", symbol: "" };
  return (
    <>
      <div className={ui.head}><div className={ui.sub}>{i.place?.name} · {t(`kind.${i.type}`)}</div><b>{t("your_order")}</b></div>
      <div className={ui.lines}>
        <section>
          {i.ended ? <p className={styles.reason}>{t(`ended.${i.ended}`)}{i.reason ? `: ${i.reason}` : ""}</p> : <>
            <div className={ui.sec}>{t("where_it_is")}</div>
            {STEPS.map((k, n) => (
              <div key={k} className={`${styles.step} ${n < i.step || i.step === 4 ? styles.done : n === i.step ? styles.now : ""}`}>
                <i>{n < i.step || i.step === 4 ? <Icon icon={Check} size={13} /> : ""}</i>
                <div><b>{t(k)}</b>{n === i.step && i.step < 4 && <span className={ui.sub}>{nowText(t, i)}</span>}</div>
              </div>
            ))}
          </>}
        </section>
        <section>
          <div className={ui.sec}>{t("what_you_ordered")}</div>
          {i.lines.map((l, n) => (
            <div key={n} className={ui.row}><span className={ui.qty}>{l.quantity}</span><span className={ui.grow}>{word(l.product, lang)}{l.note && <span className={ui.lineNote} dir="auto">{l.note}</span>}</span>
              <span className={ui.amt}>{money(l.quantity * l.price, c, lang)}</span></div>
          ))}
        </section>
      </div>
      <div className={ui.tot}><div className={ui.big}><span>{t("total")}</span><span className={ui.amt}>{money(i.total, c, lang)}</span></div></div>
      <div className={ui.acts}>
        {i.cancel ? <Button touch variant="quietDanger" data-help="cancel-order" loading={s.busy} onClick={() => void s.cancel()}>{t("cancel_order")}</Button>
          : i.restore ? <Button touch data-help="restore-order" loading={s.busy} onClick={() => void s.restore()}>{t("still_want")}</Button>
          : i.place && <Button touch data-help="order-again" onClick={() => s.again(i.place!.slug)}>{t("order_again")}</Button>}
      </div>
    </>
  );
}
