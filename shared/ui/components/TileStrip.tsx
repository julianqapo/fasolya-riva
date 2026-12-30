"use client";
// shared/ui/components/TileStrip.tsx — a page's sections or filters in its top bar, as Apple's segmented switch (owner,
// 2026-11-27): each option a name and its count, the chosen one a solid orange chip that glides from option to option
// using coordinates local to the strip (offsetLeft / offsetTop / offsetWidth / offsetHeight), so sibling layout shifts,
// scroll containers, wraps, or parent slide animations never detach the active pill outside the strip. It wraps onto
// another line when there are more options than room (owner, 2026-11-30). Pages pass it as the AppShell's `band`; a
// TileAdd at its end adds a new one. (Replaced: big white-on-orange tiles on the header band.)
import { useCallback, useEffect, useLayoutEffect, useRef, useState, type ButtonHTMLAttributes, type ReactNode } from "react";
import { m } from "motion/react";
import { Plus } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { duration, easing } from "../motion.ts";
import { useReduceMotion } from "../reduce-motion.tsx";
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

type Pill = { x: number; y: number; w: number; h: number; animate: boolean };

const useIsoLayoutEffect = typeof window !== "undefined" ? useLayoutEffect : useEffect;

export function TileStrip({ tiles, selected, onPick, label, "data-help": help, children }: Props) {
  const reduce = useReduceMotion();
  const stripRef = useRef<HTMLDivElement>(null);
  const btnRefs = useRef<Map<string, HTMLButtonElement>>(new Map());
  const prevSelected = useRef<number | string | null>(selected);
  const [pill, setPill] = useState<Pill | null>(null);

  const measure = useCallback((animate: boolean) => {
    const strip = stripRef.current;
    const btn = selected === null ? null : btnRefs.current.get(String(selected)) ?? null;
    if (!strip || !btn || btn.offsetWidth === 0 || btn.offsetHeight === 0) {
      setPill(null);
      return;
    }
    const rtl = document.documentElement.dir === "rtl";
    // In LTR, inset-inline-start: 0 is the strip's physical left edge (+offsetLeft).
    // In RTL, inset-inline-start: 0 is the strip's physical right edge, so shift left by the distance from the right edge.
    const x = rtl ? -(strip.clientWidth - btn.offsetLeft - btn.offsetWidth) : btn.offsetLeft;
    const y = btn.offsetTop;
    const w = btn.offsetWidth;
    const h = btn.offsetHeight;
    setPill((prev) => {
      if (prev && prev.x === x && prev.y === y && prev.w === w && prev.h === h) return prev;
      return { x, y, w, h, animate: animate && prev !== null };
    });
  }, [selected]);

  // Re-measure whenever the selected option or option labels/counts change. Only glide when `selected` itself changed;
  // initial mount, dynamic counts ("All" -> "All 4"), and wrapping snap cleanly without phantom drift.
  const tilesKey = tiles.map((t) => `${t.id}\u0000${t.label}\u0000${t.count ?? ""}`).join("\u0001");
  useIsoLayoutEffect(() => {
    const changed = prevSelected.current !== selected;
    prevSelected.current = selected;
    measure(changed);
  }, [measure, selected, tilesKey]);

  // Snap the pill cleanly when the strip or active tab resizes/wraps, or when <html dir> flips between LTR and RTL.
  useEffect(() => {
    const strip = stripRef.current;
    if (!strip) return;
    const active = selected === null ? null : btnRefs.current.get(String(selected)) ?? null;
    const ro = typeof ResizeObserver !== "undefined" ? new ResizeObserver(() => measure(false)) : null;
    ro?.observe(strip);
    if (active) ro?.observe(active);
    let prevDir = document.documentElement.dir;
    const mo = typeof MutationObserver !== "undefined" ? new MutationObserver(() => {
      if (document.documentElement.dir !== prevDir) { prevDir = document.documentElement.dir; measure(false); }
    }) : null;
    mo?.observe(document.documentElement, { attributes: true, attributeFilter: ["dir"] });
    return () => { ro?.disconnect(); mo?.disconnect(); };
  }, [measure, selected, tilesKey]);

  return (
    <div ref={stripRef} className={styles.strip} data-ready={pill ? "true" : undefined} role="tablist" aria-label={label}>
      {pill && (
        <m.span
          className={styles.chosen}
          aria-hidden
          initial={false}
          animate={{ x: pill.x, y: pill.y, width: pill.w, height: pill.h }}
          transition={{ duration: pill.animate && !reduce ? duration.base / 1000 : 0, ease: easing.inOut }}
        />
      )}
      {tiles.map((x) => {
        const on = x.id === selected;
        const key = String(x.id);
        return (
          <button
            key={x.id}
            ref={(el) => { if (el) btnRefs.current.set(key, el); else btnRefs.current.delete(key); }}
            type="button"
            role="tab"
            aria-selected={on}
            className={styles.tile}
            data-help={help}
            onClick={() => onPick(x.id)}
          >
            <span className={styles.label}>{x.label}</span>
            {x.count !== undefined && <span className={styles.count}>{x.count}</span>}
          </button>
        );
      })}
      {children}
    </div>
  );
}

/** The "+" at the end of a TileStrip. */
export function TileAdd({ label, ...rest }: ButtonHTMLAttributes<HTMLButtonElement> & { label: string }) {
  return (
    <button type="button" className={styles.add} aria-label={label} title={label} {...rest}><Icon icon={Plus} /></button>
  );
}
