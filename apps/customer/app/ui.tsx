// apps/customer/app/ui.tsx — small parts every customer page draws the same way (parked/apple-design/customer.html):
// a place's logo on its colour, the pin star, the search field, an empty state, a failure line with Try again. Props in,
// callbacks out; no data access.
import { Search, Star, X, TriangleAlert, type LucideIcon } from "lucide-react";
import { Icon } from "@fasolya/ui/components/Icon";
import { Button } from "@fasolya/ui/components/Button";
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

export function Empty({ icon, title, line }: { icon: LucideIcon; title: string; line: string }) {
  return (
    <div className={ui.empty}><div className={ui.emptyBox}><span className={ui.emptyIc}><Icon icon={icon} size={26} /></span><b>{title}</b><span>{line}</span></div></div>
  );
}

export function Failure({ text, onRetry, t }: { text: string; onRetry: () => void; t: T }) {
  return (
    <p className={ui.err} role="alert"><span><Icon icon={TriangleAlert} size={15} /> {text}</span>
      <Button onClick={onRetry} data-help="retry">{t("try_again")}</Button></p>
  );
}
