"use client";
// shared/ui/components/ViewSwitch.tsx — List or cards for a menu (owner, 2026-12-07; shared 2026-12-13): two icons in a
// small grey strip, the chosen one solid orange (a segmented switch). Used by the customer app's menu
// (menu-parts.tsx) and the staff Bill's dishes. Its buttons carry `menu-view`: every page using it lists it. Words: the
// shared `menu_view.*`.
import { LayoutGrid, List } from "lucide-react";
import { useT } from "../language.tsx";
import { Icon } from "./Icon.tsx";
import styles from "./ViewSwitch.module.css";

export type MenuView = "rows" | "cards";

export function ViewSwitch({ value, onChange, touch }: { value: MenuView; onChange: (v: MenuView) => void; touch?: boolean }) {
  const t = useT();
  return (
    <div role="radiogroup" aria-label={t("menu_view")} className={`${styles.vsw} ${touch ? styles.touch : ""}`}>
      {([["rows", List], ["cards", LayoutGrid]] as const).map(([v, Glyph]) => (
        <button key={v} type="button" role="radio" aria-checked={value === v} aria-label={t(`menu_view.${v}`)} title={t(`menu_view.${v}`)}
          className={value === v ? styles.on : ""} data-help="menu-view" onClick={() => onChange(v)}><Icon icon={Glyph} size={18} /></button>
      ))}
    </div>
  );
}
