// apps/customer/app/live-parts.tsx — the cards of what is happening now, as the Fresh layout draws them, shared by Orders,
// Places and a place's page (parked/apple-design/customer.html: liveCard, seatCard):
//   LiveCard: an order on its way: its place, its step, what happens now in one line, and a five-part progress bar.
//   SeatCard: "You're at <place> · Table N", which opens the table page (the bill, gifts and the people here).
// Props in, callbacks out; no data access.
import Link from "next/link";
import { ChevronLeft, ChevronRight } from "lucide-react";
import type { Seat } from "@fasolya/services/customer";
import { Icon } from "@fasolya/ui/components/Icon";
import { Logo } from "./ui.tsx";
import type { T } from "./customer-shell.tsx";
import type { OrderItem } from "./orders/orders.items.ts";
import ui from "./ui.module.css";
import styles from "./live.module.css";

export const STEPS = ["step.sent", "step.approved", "step.preparing", "step.ready", "step.done"];

/** What happens now, in one line. */
export function nowText(t: T, i: OrderItem): string {
  if (i.ended) return t(`ended.${i.ended}`);
  if (i.step === 3) return t(i.shipping || i.type === "delivery" ? "now.on_way" : "now.come");
  return t(`now.${i.step}`, { name: i.place?.name ?? "" });
}

export function LiveCard({ t, i, selected, onOpen }: { t: T; i: OrderItem; selected?: boolean; onOpen: () => void }) {
  return (
    <button type="button" className={`${styles.live} ${selected ? styles.sel : ""}`} data-help="order" onClick={onOpen}>
      {i.place && <Logo id={i.place.id} name={i.place.name} />}
      <div className={ui.grow}>
        <b>{i.place?.name}{!i.ended && <> · {t(STEPS[i.step])}</>}</b>   {/* an ended order's reason is said once, on the line under */}
        <div className={i.ended ? styles.ended : ui.sub}>{nowText(t, i)}</div>
        {!i.ended && <div className={styles.track}>{STEPS.map((k, n) => <i key={k} className={n <= i.step ? styles.on : ""} />)}</div>}
      </div>
      <span className={`${ui.sub} ${styles.next}`}><Icon icon={ChevronRight} size={16} /></span>   {/* as designed: an arrow at the end */}
    </button>
  );
}

export function LiveCards({ t, items, onOpen }: { t: T; items: OrderItem[]; onOpen: (i: OrderItem) => void }) {
  return items.length ? <div className={styles.lives}>{items.map((i) => <LiveCard key={i.key} t={t} i={i} onOpen={() => onOpen(i)} />)}</div> : null;
}

export function SeatCard({ t, seat, rtl }: { t: T; seat: Seat; rtl: boolean }) {
  return (
    <Link href={`/${seat.slug}/table`} className={`${styles.live} ${styles.seat}`} data-help="seat">
      <Logo id={seat.idBusiness} name={seat.name} />
      <div className={ui.grow}><b>{seat.place ? t("seat.title", { name: seat.name, table: seat.place }) : t("seat.title_nt", { name: seat.name })}</b><div className={ui.sub}>{t("seat.line")}</div></div>
      <span className={ui.sub}><Icon icon={rtl ? ChevronLeft : ChevronRight} size={16} /></span>
    </Link>
  );
}
