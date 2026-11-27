"use client";
// shared/ui/components/Panel.tsx — every part of a page (a bill, a list, a form): edge to edge with its neighbours, split from
// them by a hairline (the look "Apple-like + Blanc menu", 2026-11-27), with a slim title bar; on tablet and desktop it
// takes its share of the screen and scrolls inside itself, and that collapses to its title bar so the other parts
// get the space (CLAUDE.md section 6, FITS THE SCREEN, SCROLLS INSIDE, COLLAPSES TO FOCUS). The choice is remembered
// on this device per page and panel. Side by side (a PANEL ROW, base.css) a closed part becomes a slim strip with its
// title written down it, and its column hands its width to the others; stacked it folds to its title bar. Each panel has its own share of the height (`size`) and scrolls inside itself, so
// what is in one panel never changes the size or place of another; only collapsing hands its space to the others. Collapsing moves the panels with layout animations (transforms), never by animating height.
import { useId, type ReactNode } from "react";
import { AnimatePresence, m } from "motion/react";
import { ChevronDown } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { useStored } from "../stored.ts";
import { useLanguage } from "../language.tsx";
import { LANGUAGES } from "../i18n.ts";
import { duration, easing } from "../motion.ts";
import { panelHelp } from "../help.ts";
import styles from "./Panel.module.css";

type Props = {
  page: string;                 // the page's path, e.g. "design/motion": with id, the key the choice is remembered under
  id: string;
  title: string;
  t: (key: string) => string;
  actions?: ReactNode;          // small things next to the title (a total, a count)
  footer?: ReactNode;           // buttons that stay in view under the scrolling content (Add, Send)
  size?: number;                // its share of the column's height, against the other panels' (default 1)
  collapsible?: boolean;
  className?: string;
  tone?: "plain" | "canvas";    // plain: white, for lists and details; canvas: the page's grey, for a grid of cards (dishes, tickets)
  children: ReactNode;
};

const move = { duration: duration.base / 1000, ease: easing.inOut };

export function Panel({ page, id, title, t, actions, footer, size = 1, collapsible = true, className, tone = "plain", children }: Props) {
  const [stored, store] = useStored(`fasolya:panel:${page}/${id}`, "open");
  const collapsed = collapsible && stored === "closed";
  const rtl = LANGUAGES[useLanguage().language].dir === "rtl";
  const bodyId = useId();
  return (
    <m.section layout transition={move} aria-label={title}
      data-collapsed={collapsed ? "true" : "false"}
      className={[styles.panel, collapsed && styles.collapsed, tone === "canvas" && styles.canvas, className].filter(Boolean).join(" ")}
      style={{ "--size": size } as React.CSSProperties}>
      <m.header layout="position" transition={move} className={styles.header}>
        <h2 className={styles.title}>{title}</h2>
        {actions}
        {collapsible && (
          <button type="button" className={styles.toggle} aria-expanded={!collapsed} aria-controls={bodyId}
            aria-label={`${t(collapsed ? "expand" : "collapse")}: ${title}`} data-help={panelHelp.id}
            onClick={() => store(collapsed ? "open" : "closed")}>
            {/* down when open; points along the reading direction when collapsed */}
            <m.span className={styles.chevron} animate={{ rotate: collapsed ? (rtl ? 90 : -90) : 0 }} transition={move}>
              <Icon icon={ChevronDown} />
            </m.span>
          </button>
        )}
      </m.header>
      <AnimatePresence initial={false}>
        {!collapsed && (
          <m.div key="body" id={bodyId} className={styles.body} initial={{ opacity: 0 }} animate={{ opacity: 1, transition: move }}
            exit={{ opacity: 0, transition: { duration: 0.1 } }}>
            {children}
          </m.div>
        )}
        {!collapsed && footer && (
          <m.div key="footer" className={styles.footer} initial={{ opacity: 0 }} animate={{ opacity: 1, transition: move }}
            exit={{ opacity: 0, transition: { duration: 0.1 } }}>{footer}</m.div>
        )}
      </AnimatePresence>
    </m.section>
  );
}
