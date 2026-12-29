// apps/customer/app/ui.tsx — small parts every customer page draws the same way (parked/apple-design/customer.html):
// a place's logo on its colour, the pin star, the search field, an empty state, a failure line with Try again, and the
// shared Button, large for a main action and in proportion inside a row under a finger. Props in,
// callbacks out; no data access.
import { Search, Star, X, TriangleAlert, type LucideIcon } from "lucide-react";
import { retryHelps } from "@fasolya/services/errors";
import { Icon } from "@fasolya/ui/components/Icon";
import type { ComponentProps } from "react";
import { Button as SharedButton } from "@fasolya/ui/components/Button";
import { Skeleton } from "@fasolya/ui/components/Skeleton";
import { useLayoutClass } from "@fasolya/ui/useLayoutClass";
import { initials } from "@fasolya/ui/components/MonogramBadge";
import ui from "./ui.module.css";

type T = (key: string, vars?: Record<string, string | number>) => string;

/** A place's colour, the same every time for the same place (no colour is saved per place: one of four theme tones). */
export const toneOf = (id: number) => ui[`tone${Math.abs(id) % 4}`];

export function Logo({ id, name, className = "" }: { id: number; name: string; className?: string }) {
  return <span className={`${ui.logo} ${toneOf(id)} ${className}`} aria-hidden>{initials(name)}</span>;
}

export function PinStar({ on, onPin, t }: { on: boolean; onPin: () => void; t: T }) {
  return (
    <button type="button" className={`${ui.pin} ${on ? ui.on : ""}`} data-help="pin" aria-pressed={on} aria-label={t(on ? "unpin" : "pin")}
      onClick={(e) => { e.preventDefault(); e.stopPropagation(); onPin(); }}>
      <Icon icon={Star} size={18} />
    </button>
  );
}

export function SearchField({ value, onChange, onClear, placeholder, t }: { value: string; onChange: (v: string) => void; onClear: () => void; placeholder: string; t: T }) {
  return (
    <label className={ui.sfield}>
      <Icon icon={Search} size={17} />
      <input type="search" value={value} placeholder={placeholder} onChange={(e) => onChange(e.target.value)} data-help="search" />
      {value && <button type="button" className={ui.sclear} onClick={onClear} data-help="search" aria-label={t("clear")}><Icon icon={X} size={13} /></button>}
    </label>
  );
}

/** A page's whole-body message, the same on every page (owner, 2026-12-01: "so the user knows it is the same app"):
 *  centred in the space the page has, its icon, what is (not) here, the next step, and that step's button when there is
 *  one. Used for an empty page, a page that failed to load (PageFailure) and a step in progress (joining a table). A page
 *  returns it straight into its body, never inside a list, which is only as tall as its rows (Orders' empty state sat at
 *  the top while History's was centred). */
export function Empty({ icon, title, line, action }: { icon: LucideIcon; title: string; line: string; action?: React.ReactNode }) {
  return (
    <div className={ui.empty}><div className={ui.emptyBox}><span className={ui.emptyIc}><Icon icon={icon} size={26} /></span><b>{title}</b><span>{line}</span>
      {action && <div className={ui.emptyAct}>{action}</div>}</div></div>
  );
}

/** The shared Button at the 48px touch size on a phone and a tablet, its compact size with a mouse (CLAUDE.md section 6:
 *  touch targets at least 48px; STRICT SCREEN RULES 17). Every customer page uses this one, so no button is left at 34px
 *  under a finger (a scan found Place order, Order again and Gift it at 34px on the iPad). */
/** The shared Button, as Apple sizes it on each device (STRICT SCREEN RULES 21): under a finger a window's footer and a
 *  page's main action (`touch`) are the large 48px button; a button inside a row or a card keeps its normal look, in
 *  proportion to its row, and takes its 48px touch invisibly around it (ui.module.css .tap). On a large screen every
 *  button is its normal size. */
export function Button({ touch, className, ...p }: ComponentProps<typeof SharedButton>) {
  const finger = useLayoutClass() !== "desktop";
  return <SharedButton touch={finger && touch} className={[finger && !touch ? ui.tap : "", className ?? ""].join(" ").trim() || undefined} {...p} />;
}

/** While a page reads what it shows: placeholder shapes where its content will appear, gently pulsing (the shared
 *  Skeleton; owner, 2026-12-01, ui-instructions.txt section 6: placeholder shapes, never a blank page or a bare
 *  "Loading…" line). `rows` for a list of rows (places, visits, a menu), `cards` for a list of cards (orders). They fade
 *  in after 300ms, so a quick read never flashes them; the words are still read out to a screen reader. */
export function Loading({ t, shape = "rows", count = 4 }: { t: T; shape?: "rows" | "cards"; count?: number }) {
  return (
    <div className={ui.skel} aria-busy aria-label={t("loading")}>
      {Array.from({ length: count }, (_, i) => (
        <div key={i} className={shape === "cards" ? ui.skelCard : ui.skelRow}>
          <Skeleton width={44} height={44} radius={12} />
          <span className={ui.skelLines}><Skeleton width="58%" height={14} radius={6} /><Skeleton width="36%" height={11} radius={6} /></span>
        </div>
      ))}
    </div>
  );
}

/** A page that could not read anything: Empty's centred layout with what happened and Try again. A failure while the
 *  page already shows rows stays the short line over them (Failure), so the rows stay in view. */
export function PageFailure({ text, onRetry, t, code }: { text: string; onRetry: () => void; t: T; code?: string | null }) {
  return <Empty icon={TriangleAlert} title={t("load_failed")} line={text}
    action={retryHelps(code) ? <Button touch variant="primary" onClick={onRetry} data-help="retry">{t("try_again")}</Button> : undefined} />;
}

/** A failure over rows that are already shown: one line with Try again when retrying can help. */
export function Failure({ text, onRetry, t, code }: { text: string; onRetry: () => void; t: T; code?: string | null }) {
  return (
    <p className={ui.err} role="alert"><span><Icon icon={TriangleAlert} size={15} /> {text}</span>
      {retryHelps(code) && <Button onClick={onRetry} data-help="retry">{t("try_again")}</Button>}</p>
  );
}
