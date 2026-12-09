// shared/ui/components/BackLink.tsx — the one Back of the staff app (CLAUDE.md section 1: a page never builds its own
// button): an arrow and its words in the accent colour ("← Customers", back from a detail to its list on a phone, or "←
// Floor" in the Bill's top bar), or `compact`, a grey chevron before a title (the Bill on a large screen and a tablet).
// Under a finger it takes a 48px touch that does not show (STRICT SCREEN RULES 21). Why shared (owner, 2026-12-09):
// twelve pages each built their own, about 26px tall with no touch area, so Back often took two tries on a phone; and one
// copy had already drifted (Inventory's words lighter than the others).
import { ArrowLeft, ArrowRight, ChevronLeft, ChevronRight } from "lucide-react";
import { Icon } from "./Icon.tsx";
import styles from "./BackLink.module.css";

type Props = {
  label: string;               // where it goes back to; the words beside the arrow, or the chevron's name read aloud
  rtl: boolean;                // the arrow points to the reading start
  onClick: () => void;
  compact?: boolean;           // only a chevron (its label then in aria-label and title)
  name?: string;               // the full name read aloud when the words are short ("Back to the floor" beside "Floor")
  className?: string;          // where the page places it (a margin, its place in a grid), never its look
  "data-help": string;         // its help id, or OBVIOUS (shared/ui/help.ts)
};

export function BackLink({ label, rtl, onClick, compact = false, name, className, "data-help": help }: Props) {
  if (compact)
    return (
      <button type="button" className={[styles.icon, className].filter(Boolean).join(" ")} data-help={help} onClick={onClick}
        aria-label={label} title={label}><Icon icon={rtl ? ChevronRight : ChevronLeft} size={16} /></button>
    );
  return (
    <button type="button" className={[styles.back, className].filter(Boolean).join(" ")} data-help={help} onClick={onClick}
      aria-label={name} title={name}>
      <Icon icon={rtl ? ArrowRight : ArrowLeft} size={16} />{label}</button>
  );
}
