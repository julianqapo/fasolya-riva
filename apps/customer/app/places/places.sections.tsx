// apps/customer/app/places/places.sections.tsx — Places' parts, as parked/apple-design/customer.html ("Fresh") draws
// them: the search, the type chips with Near me, every place (its logo, name, kind · city · km, "Not taking orders
// now", its pin star), and "Right now · Your orders" beside the list on large screens. Each view arranges them. Props
// in, callbacks out; no data access.
import Link from "next/link";
import { MapPin, Search } from "lucide-react";
import type { Language } from "@fasolya/ui/i18n";
import { Icon } from "@fasolya/ui/components/Icon";
import { Empty, Failure, Logo, PinStar, SearchField } from "../ui.tsx";
import type { PlacesState } from "./places.logic.ts";
import { TYPES } from "./places.logic.ts";
import type { T } from "../customer-shell.tsx";
import ui from "../ui.module.css";
import styles from "./places.module.css";

export type ViewProps = { t: T; rtl: boolean; lang: Language; greeting: string; s: PlacesState };

export function Search_({ t, s }: { t: T; s: PlacesState }) {
  return <SearchField value={s.text} onChange={s.setText} onClear={s.clear} placeholder={t("search")} t={t} />;
}

export function Chips({ t, s }: { t: T; s: PlacesState }) {
  return (
    <>
      {TYPES.map((k) => (
        <button key={k || "all"} type="button" className={`${ui.chip} ${s.type === k ? ui.on : ""}`} data-help="type" aria-pressed={s.type === k}
          onClick={() => s.setType(k)}>{t(k ? `type.${k}` : "type.all")}</button>
      ))}
      <button type="button" className={`${ui.chip} ${s.near ? ui.on : ""}`} data-help="near" aria-pressed={s.near} onClick={s.toggleNear}>
        <Icon icon={MapPin} size={14} />{t("near")}
      </button>
    </>
  );
}

export function PlaceList({ t, lang, s }: { t: T; lang: Language; s: PlacesState }) {
  if (!s.list.length && !s.loading && !s.error) return <Empty icon={Search} title={t("none.title")} line={t("none.line")} />;
  return (
    <div>
      {s.error && <Failure text={t(s.error)} onRetry={s.retry} t={t} />}
      {s.list.length > 0 && <h2 className={ui.area}>{t(s.near ? "nearest" : "all_places")}</h2>}
      <div className={styles.list}>
        {s.list.map((p) => (
          <Link key={p.id} href={`/${p.slug}`} className={styles.place} data-help="place">
            <Logo id={p.id} name={p.name} className={styles.logo} />
            <div className={ui.grow}>
              <b>{p.name}</b>
              <span className={ui.sub}>{[t(`kind.${p.type}`), p.city?.[lang], p.distanceKm != null ? t("km", { n: p.distanceKm }) : null].filter(Boolean).join(" · ")}</span>
              {!p.takesOrders && <span className={styles.off}>{t("not_taking")}</span>}
            </div>
            <PinStar on={p.pinned} onPin={() => void s.pin(p)} t={t} />
          </Link>
        ))}
      </div>
      {s.loading && <p className={styles.loading}>{t("loading")}</p>}
      {/* the next 30 load when the end of the list comes into view */}
      {s.hasMore && <MoreWhenSeen onSeen={s.more} />}
    </div>
  );
}

function MoreWhenSeen({ onSeen }: { onSeen: () => void }) {
  return <div className={styles.more} ref={(el) => {
    if (!el) return;
    const io = new IntersectionObserver((e) => { if (e[0]?.isIntersecting) { io.disconnect(); onSeen(); } });
    io.observe(el);
  }} />;
}

/** "Right now · Your orders" beside the list on large screens: the orders on their way (Orders) and Order again. */
export function RightNow({ t }: { t: T }) {
  return (
    <>
      <div className={ui.head}><div className={ui.sub}>{t("right_now")}</div><b>{t("your_orders")}</b></div>
      <div className={ui.lines}><p className={styles.nothing}>{t("nothing_on_way")}</p></div>
    </>
  );
}
