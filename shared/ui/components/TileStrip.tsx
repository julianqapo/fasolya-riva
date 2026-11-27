"use client";
// shared/ui/components/TileStrip.tsx — a row of tiles on a page's header band (the bright look, 2026-11-27; like a week
// strip): each tile a name and its count, the chosen one a white tile that glides from tile to tile (layout animation:
// transforms only). It slides sideways inside itself when there are more tiles than room. Pages pass it as the
// AppShell's `band`; a TileAdd at its end adds a new one. Used for the Menu's sections.
import { useId, type ButtonHTMLAttributes, type ReactNode } from "react";
import { m } from "motion/react";
import { Plus } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { duration, easing } from "../motion.ts";
import styles from "./TileStrip.module.css";

export type Tile = { id: number | string; label: string; count?: string };

type Props = {
  tiles: Tile[];
  selected: number | string | null;
  onPick: (id: number | string) => void;
  label: string;                 // what the tiles are, for screen readers ("Sections")
  "data-help": string;           // the help entry of a tile (each tile does the same thing)
  children?: ReactNode;          // a TileAdd at the end
};

export function TileStrip({ tiles, selected, onPick, label, "data-help": help, children }: Props) {
  const group = useId();
  return (
    <div className={styles.strip} role="tablist" aria-label={label}>
      {tiles.map((x) => {
        const on = x.id === selected;
        return (
          <button key={x.id} type="button" role="tab" aria-selected={on} className={styles.tile} data-help={help} onClick={() => onPick(x.id)}>
            {on && <m.span layoutId={`tile-${group}`} className={styles.chosen} aria-hidden
              transition={{ duration: duration.base / 1000, ease: easing.inOut }} />}
            <span className={styles.label}>{x.label}</span>
            {x.count !== undefined && <span className={styles.count}>{x.count}</span>}
          </button>
        );
      })}
      {children}
    </div>
  );
}

/** The dashed "+" tile at the end of a TileStrip. */
export function TileAdd({ label, ...rest }: ButtonHTMLAttributes<HTMLButtonElement> & { label: string }) {
  return (
    <button type="button" className={styles.add} aria-label={label} title={label} {...rest}><Icon icon={Plus} /></button>
  );
}
