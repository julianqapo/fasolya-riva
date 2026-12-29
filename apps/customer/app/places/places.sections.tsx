// apps/customer/app/places/places.sections.tsx — Places' parts, as parked/apple-design/customer.html ("Fresh") draws
// them: the search, the type chips with Near me, every place (its logo, name, kind · city · km, "Not taking orders
// now", its pin star), and "Right now · Your orders" beside the list on large screens. Each view arranges them. Props
// in, callbacks out; no data access.
import { Reveal } from "@fasolya/ui/components/Reveal";
import Link from "next/link";
import { ChevronLeft, ChevronRight, MapPin, Search } from "lucide-react";
import { formatNumber, type Language } from "@fasolya/ui/i18n";
import { Icon } from "@fasolya/ui/components/Icon";
import { Empty, Failure, Loading, Logo, PageFailure, PinStar, SearchField } from "../ui.tsx";
import { word } from "../format.ts";
import type { PlacesState } from "./places.logic.ts";
import { TYPES } from "./places.logic.ts";
import type { T } from "../customer-shell.tsx";
import type { NowState } from "../now.logic.ts";
import { LiveCards, SeatCard } from "../live-parts.tsx";
import { useRouter } from "next/navigation";
import ui from "../ui.module.css";
import styles from "./places.module.css";

export type ViewProps = { t: T; rtl: boolean; lang: Language; s: PlacesState; now: NowState };

export function Search_({ t, s }: { t: T; s: PlacesState }) {
  return <SearchField value={s.text} onChange={s.setText} onClear={s.clear} placeholder={t("search")} t={t} />;
}

/** "Near me": sorts the places by distance. On the phone it sits beside the search (owner, 2026-12-07, unslop pass: as the
 *  last chip it wrapped onto a row of its own and looked left behind); on larger screens it ends the chips' row. */
export function Near({ t, s }: { t: T; s: PlacesState }) {
  return (
    <button type="button" className={`${ui.chip} ${s.near ? ui.on : ""}`} data-help="near" aria-pressed={s.near} onClick={s.toggleNear}>
      <Icon icon={MapPin} size={14} />{t("near")}
    </button>
  );
}

export function Chips({ t, s, near = true }: { t: T; s: PlacesState; near?: boolean }) {
  return (
    <>
      {TYPES.map((k) => (
        <button key={k || "all"} type="button" className={`${ui.chip} ${s.type === k ? ui.on : ""}`} data-help="type" aria-pressed={s.type === k}
          onClick={() => s.setType(k)}>{t(k ? `type.${k}` : "type.all")}</button>
      ))}
      {near && <Near t={t} s={s} />}
    </>
  );
}

export function PlaceList({ t, lang, s }: { t: T; lang: Language; s: PlacesState }) {
  // nothing shown yet: loading, failed or none, each centred in the page's body as on every page
  if (!s.list.length) return s.error ? <PageFailure text={t(s.error)} code={s.error} onRetry={s.retry} t={t} />
    : s.loading ? <Loading t={t} /> : <Empty icon={Search} title={t("none.title")} line={t("none.line")} />;
  return (
    <div className={ui.stack}>
      <Reveal show={!!s.error}>{s.error && <Failure text={t(s.error)} code={s.error} onRetry={s.retry} t={t} />}</Reveal>
      {s.list.length > 0 && <h2 className={ui.area}>{t(s.near ? "nearest" : "all_places")}</h2>}
      <div className={`${ui.list} ${ui.cards}`}>
      <div className={styles.list}>
        {s.list.map((p) => (
          <Link key={p.id} href={`/${p.slug}`} className={styles.place} data-help="place">
            <Logo id={p.id} name={p.name} className={styles.logo} />
            <div className={ui.grow}>
              <b>{p.name}</b>
              <span className={ui.sub}>{[t(`kind.${p.type}`), p.city ? word(p.city, lang) : null, p.distanceKm != null ? t("km", { n: formatNumber(p.distanceKm, lang, Number.isInteger(p.distanceKm) ? 0 : 1) }) : null].filter(Boolean).join(" · ")}</span>
              {!p.takesOrders && <span className={styles.off}>{t("not_taking")}</span>}
            </div>
            <PinStar on={p.pinned} onPin={() => void s.pin(p)} t={t} />
          </Link>
        ))}
      </div>
      <Reveal show={s.loading}><p className={ui.note}>{t("loading")}</p></Reveal>
      <Reveal show={!!s.moreError}>{s.moreError && <Failure text={t(s.moreError)} code={s.moreError} onRetry={s.more} t={t} />}</Reveal>
      {/* the next 30 load when the end of the list comes into view; once they failed, only Try again asks for them */}
      {s.hasMore && !s.moreError && <MoreWhenSeen onSeen={s.more} />}
      </div>
    </div>
  );
}

function MoreWhenSeen({ onSeen }: { onSeen: () => void }) {
  return <div className={styles.more} ref={(el) => {
    if (!el) return;
    const io = new IntersectionObserver((e) => { if (e[0]?.isIntersecting) { io.disconnect(); onSeen(); } });
    io.observe(el);
    return () => io.disconnect();   // the one before stops watching, so the end of the list asks once, not once per draw
  }} />;
}

/** "Right now · Your orders" beside the list on large screens: the orders on their way (each opens on Orders), and Order
 *  again with the places of finished orders and table visits. */
export function RightNow({ t, rtl, now }: { t: T; rtl: boolean; now: NowState }) {
  const router = useRouter();
  return (
    <>
      <div className={ui.head}><div className={ui.sub}>{t("right_now")}</div><b>{t("your_orders")}</b></div>
      <div className={ui.lines}>
        <div className={styles.nowBox}>
          {now.items.length ? <LiveCards t={t} items={now.items} onOpen={(i) => router.push(`/orders?order=${i.key}`)} />
            : <p className={styles.nothing}>{t("nothing_on_way")}</p>}
        </div>
        {now.again.length > 0 && <>
          <div className={ui.sec}>{t("order_again")}</div>
          {now.again.map((p) => (
            <Link key={p.id} href={`/${p.slug}`} className={ui.row} data-help="again">
              <Logo id={p.id} name={p.name} /><span className={ui.grow}>{p.name}</span>
              <span className={ui.sub}><Icon icon={rtl ? ChevronLeft : ChevronRight} size={16} /></span>
            </Link>
          ))}
        </>}
      </div>
    </>
  );
}

/** Above the list: the table you sit at, and on the phone your orders on their way. */
export function NowTop({ t, rtl, now, withOrders }: { t: T; rtl: boolean; now: NowState; withOrders: boolean }) {
  const router = useRouter();
  if (!now.seat && !(withOrders && now.items.length)) return null;
  return (
    <div className={`${styles.now} ${ui.list} ${ui.cards}`}>
      {now.seat && <SeatCard t={t} seat={now.seat} rtl={rtl} />}
      {withOrders && <LiveCards t={t} items={now.items} onOpen={(i) => router.push(`/orders?order=${i.key}`)} />}
    </div>
  );
}
