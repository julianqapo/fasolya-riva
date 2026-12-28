"use client";
// shared/ui/components/Modal.tsx — every modal, sheet and confirm dialog in every app (CLAUDE.md section 1: never a
// page-only copy). Opening: a point of light appears (at the button that opened it), stretches into a line, then
// blooms into the card; the content fades in. Closing plays it back, faster. On phones it is a sheet from the bottom
// edge. A modal opened from a modal sits on top; the one under it moves back. Escape, focus trap, scroll lock.
// Reduced motion: a plain 120ms fade. (ui-instructions.txt section 5; timings from motion.ts.)
// Every window has a clear header band (CLAUDE.md section 6, CLEAR HEADERS): an icon for what kind of window it is, the
// title, one line saying where you are, Back when it was opened from another window, and Close. icon and context are
// required, so a window without them does not compile. Every window also has its own "?" just before Close (owner,
// 2026-12-08: one help that explains everything becomes overwhelming): help is that window's own help (its page's
// help.windows); only the help windows themselves pass null, and the windows of a page whose help is questions (owner,
// 2026-12-13: its steps walk through the windows, and its panel floats above them). shared/ui/help-check.test.ts checks each window's buttons.
import { useEffect, useId, useLayoutEffect, useRef, useSyncExternalStore, type ReactNode } from "react";
import { createPortal } from "react-dom";
import { AnimatePresence, m, useIsPresent } from "motion/react";
import { ChevronLeft, ChevronRight, X, type LucideIcon } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { HelpButton } from "./HelpButton.tsx";
import type { ModalHelp } from "../help.ts";
import { modalStack } from "./modal-stack.ts";
import { dockLayout, helpDock } from "./help-dock.ts";
import { duration, easing } from "../motion.ts";
import { useLayoutClass, useViewport } from "../useLayoutClass.ts";
import { useReduceMotion } from "../reduce-motion.tsx";
import { useLanguage } from "../language.tsx";
import { LANGUAGES } from "../i18n.ts";
import styles from "./Modal.module.css";

type Props = {
  open: boolean;
  onClose: () => void;
  title: string;
  icon: LucideIcon;                // what kind of window: help, warning, an order…
  context: string;                 // where you are: the page, or the window this one was opened from
  tone?: "accent" | "danger";      // danger: the window leads to something that cannot be undone
  back?: { label: string; onBack: () => void };   // opened from another window: goes back to it
  closeLabel: string;              // the translated "Close" (views pass t("close"))
  origin?: DOMRect | null;         // the button that opened it: where the point of light appears
  footer?: ReactNode;
  frozen?: boolean;               // FREEZE RULE (owner, 2026-12-16): a failed save froze the fields; the body cannot be changed, only Try again (footer) or Close (cancel, fresh key)
  wide?: boolean;                  // a window with a list beside its form or the number pad: up to 760px on a large screen
  children: ReactNode;
  help: ModalHelp | null;          // required: the window's own "?" (null for the help windows, and on a page whose help is questions; CLAUDE.md section 7)
};

const FOCUSABLE = 'a[href],button:not([disabled]),input:not([disabled]),select:not([disabled]),textarea:not([disabled]),[tabindex]:not([tabindex="-1"])';
const s = (ms: number) => ms / 1000;

/** Keeps the last non-null payload of a modal while it plays its 300ms exit animation, so the title and body never flash
 *  blank or switch modes mid-close (STRICT SCREEN RULES 27). */
export function useLast<T>(value: T | null | undefined): T | null {
  const kept = useRef<T | null>(value ?? null);
  if (value !== null && value !== undefined) kept.current = value;
  return value ?? kept.current;
}

export function Modal(props: Props) {
  // the portal needs the browser's document; the static build draws nothing here
  const mounted = useSyncExternalStore(() => () => {}, () => true, () => false);
  return mounted ? createPortal(<AnimatePresence>{props.open && <ModalLayer {...props} />}</AnimatePresence>, document.body) : null;
}

function ModalLayer({ onClose, title, icon, context, tone = "accent", back, closeLabel, origin, footer, frozen = false, wide = false, children, help }: Props) {
  const rtl = LANGUAGES[useLanguage().language].dir === "rtl";
  const id = useId();
  const cardRef = useRef<HTMLDivElement>(null);
  const reduce = useReduceMotion();
  const layout = useLayoutClass();
  const phone = layout === "phone";
  const { w: vw, h: vh } = useViewport();
  const stack = useSyncExternalStore(modalStack.subscribe, modalStack.snapshot, modalStack.snapshot);
  const covered = stack.includes(id) && stack[stack.length - 1] !== id;
  // the help panel open beside it (a page whose help is questions): the window glides aside and both sit side by side
  // (help-dock.ts; owner, 2026-12-13). Not on a phone, where the help is a sheet at the bottom.
  const dock = useSyncExternalStore(helpDock.subscribe, helpDock.snapshot, helpDock.snapshot);

  // join the stack and lock the page's scroll; leave it the moment closing starts, not when the closing animation ends,
  // so the next tap, Escape and scroll already reach the page or the modal underneath (a waiter taps again at once)
  const present = useIsPresent();
  const before = useRef<HTMLElement | null>(null);
  useLayoutEffect(() => {
    before.current = document.activeElement as HTMLElement | null;
    modalStack.push(id);
    document.body.style.overflow = "hidden";
    cardRef.current?.querySelector<HTMLElement>(FOCUSABLE)?.focus() ?? cardRef.current?.focus();
  }, [id]);
  useLayoutEffect(() => {
    const leave = () => {
      if (!modalStack.snapshot().includes(id)) return;
      modalStack.remove(id);
      if (modalStack.size() === 0) document.body.style.overflow = "";
      before.current?.focus?.();
    };
    if (!present) leave();
    return leave;
  }, [id, present]);

  // Escape closes only the top modal; Tab stays inside it
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (!present || !modalStack.isTop(id)) return;
      if ((e.target as Element | null)?.closest?.("[data-help-panel]")) return;   // the help panel's own keys (HelpPanel.tsx)
      if (e.key === "Escape") { e.preventDefault(); onClose(); return; }
      if (e.key !== "Tab" || !cardRef.current) return;
      const items = [...cardRef.current.querySelectorAll<HTMLElement>(FOCUSABLE)];
      if (items.length === 0) return;
      const [first, last] = [items[0], items[items.length - 1]];
      if (e.shiftKey && document.activeElement === first) { e.preventDefault(); last.focus(); }
      else if (!e.shiftKey && document.activeElement === last) { e.preventDefault(); first.focus(); }
    };
    document.addEventListener("keydown", onKey);
    return () => document.removeEventListener("keydown", onKey);
  }, [id, onClose, present]);

  // an error that appears below what the window shows is scrolled into view, so pressing a button never looks like
  // nothing happened (2026-12-11: "Add product" on an empty form put "Write a name in at least one language." under the
  // fold of the window's body, and the owner saw no answer). Each error line is a role="alert" (most inside a Reveal):
  // the moment its words appear, the body scrolls just enough to show it, once its Reveal has opened.
  useEffect(() => {
    const card = cardRef.current;
    if (!card) return;
    const said = new WeakMap<Element, string>();
    let wait = 0;
    const look = () => {
      for (const alert of card.querySelectorAll(`.${styles.body} [role="alert"]`)) {
        const words = alert.textContent?.trim() ?? "";
        if (words === (said.get(alert) ?? "")) continue;
        said.set(alert, words);
        if (!words) continue;
        window.clearTimeout(wait);
        wait = window.setTimeout(() => alert.scrollIntoView({ block: "nearest", behavior: reduce ? "auto" : "smooth" }), reduce ? 0 : duration.base);
      }
    };
    look();
    const watch = new MutationObserver(look);
    watch.observe(card, { childList: true, characterData: true, subtree: true });
    return () => { watch.disconnect(); window.clearTimeout(wait); };
  }, [reduce]);

  useLayoutEffect(() => {
    helpDock.setModal(id, wide ? 760 : 440);
    return () => helpDock.setModal(id, null);
  }, [id, wide]);
  const lay = !phone && dock.panel ? dockLayout(vw, wide ? 760 : 440, dock.panel.w, dock.panel.side) : null;

  const open = s(duration.modal);
  const close = 0.3;
  const full = wide ? 760 : 440;   // the card's own width (Modal.module.css), so the line of light spans exactly the window
  const width = Math.min(full, vw - 32);
  const from = origin
    ? { x: origin.left + origin.width / 2 - vw / 2, y: origin.top + origin.height / 2 - vh / 2 }
    : { x: 0, y: 0 };

  // reduced motion: everything is a short fade
  const fade = { initial: { opacity: 0 }, animate: { opacity: 1 }, exit: { opacity: 0 }, transition: { duration: 0.12 } };

  const card = (
    <m.div
      ref={cardRef} role="dialog" aria-modal="true" aria-labelledby={`${id}-title`} tabIndex={-1}
      className={[styles.card, wide && styles.wide, phone && styles.sheet].filter(Boolean).join(" ")}
      {...(reduce ? fade : phone ? {
        initial: { y: "100%" }, animate: { y: 0, transition: { duration: s(duration.slow), ease: easing.out } },
        exit: { y: "100%", transition: { duration: close, ease: easing.in } },
      } : {
        // 0-120ms nothing, 120-260ms still a line, 260-520ms the line blooms into the card
        initial: { opacity: 0, scaleY: 0.012 },
        animate: { opacity: [0, 0, 1, 1], scaleY: [0.012, 0.012, 0.012, 1],
          transition: { duration: open, times: [0, 0.46, 0.5, 1], ease: easing.out } },
        exit: { opacity: [1, 1, 0], scaleY: [1, 0.012, 0.012], transition: { duration: close, times: [0, 0.6, 1], ease: easing.in } },
      })}
      style={{ originY: 0.5, maxWidth: lay?.windowW, maxHeight: phone && dock.panel?.sheet ? `calc(100dvh - ${dock.panel.sheet + 8}px)` : undefined }}
    >
      {phone && !reduce && <m.div className={styles.sheetLine} initial={{ opacity: 1 }} animate={{ opacity: 0 }} transition={{ duration: s(duration.slow) }} />}
      <m.div
        style={{ display: "contents" }}
        initial="hidden" animate="shown" exit="hidden"
        variants={{ hidden: {}, shown: { transition: { delayChildren: reduce ? 0 : phone ? 0.12 : open + 0.08, staggerChildren: 0.04 } } }}
      >
        <Part reduce={reduce} className={styles.header}>
          {back && (
            <button type="button" className={styles.back} onClick={back.onBack}>
              <Icon icon={rtl ? ChevronRight : ChevronLeft} size={16} />{back.label}
            </button>
          )}
          <span className={[styles.badge, tone === "danger" && styles.badgeDanger].filter(Boolean).join(" ")}><Icon icon={icon} size={18} /></span>
          <div className={styles.heading}>
            <h2 id={`${id}-title`} className={styles.title}>{title}</h2>
            <p className={styles.context}>{context}</p>
          </div>
          {help && <HelpButton help={help.of} t={help.t} rtl={rtl} inWindow />}
          <button type="button" className={styles.close} onClick={onClose} aria-label={closeLabel}><Icon icon={X} size={17} /></button>
        </Part>
        <Part reduce={reduce} className={styles.body}>{frozen ? <fieldset disabled style={{ border: 0, margin: 0, padding: 0, minWidth: 0 }}>{children}</fieldset> : children}</Part>
        {footer && <Part reduce={reduce} className={styles.footer}>{footer}</Part>}
      </m.div>
    </m.div>
  );

  return (
    <m.div
      data-layout={layout}
      className={[styles.layer, phone && styles.sheetLayer].filter(Boolean).join(" ")}
      style={present ? undefined : { pointerEvents: "none" }}
      // a modal under another one moves back and dims a little
      animate={{ scale: covered ? 0.96 : 1, opacity: covered ? 0.7 : 1 }}
      transition={{ duration: s(duration.base), ease: easing.inOut }}
    >
      <m.div className={styles.backdrop} onClick={onClose} aria-hidden
        initial={{ opacity: 0 }} animate={{ opacity: covered ? 0 : 0.7 }} exit={{ opacity: 0 }}
        transition={{ duration: reduce ? 0.12 : s(duration.fast) }} />
      <m.div className={styles.dock} data-rests-moved initial={false} animate={{ x: lay?.dx ?? 0 }}
        transition={{ duration: reduce ? 0 : s(duration.slow), ease: easing.inOut }}>
      {!reduce && !phone && (
        <m.div className={styles.light} aria-hidden
          initial={{ opacity: 0, x: from.x, y: from.y, scaleX: 1 }}
          animate={{ opacity: [0, 1, 1, 0], x: [from.x, 0, 0, 0], y: [from.y, 0, 0, 0], scaleX: [1, 1, width / 6, width / 6],
            transition: { duration: open, times: [0, 0.23, 0.5, 0.8], ease: easing.out } }}
          exit={{ opacity: [0, 1, 0], scaleX: [width / 6, width / 6, 1], transition: { duration: close, times: [0, 0.6, 1] } }}
        />
      )}
      {card}
      </m.div>
    </m.div>
  );
}

/** One part of the modal (header, body, footer): fades in and rises 8px after the card has formed. */
function Part({ reduce, className, children }: { reduce: boolean | null; className: string; children: ReactNode }) {
  return (
    <m.div className={className}
      // leaving: the content fades out first and fast (0.1s), then the card collapses (ui-instructions.txt section 5)
      variants={reduce ? { hidden: { opacity: 0, transition: { duration: 0.1 } }, shown: { opacity: 1 } }
        : { hidden: { opacity: 0, y: 8, transition: { duration: 0.1, ease: easing.in } },
            shown: { opacity: 1, y: 0, transition: { duration: s(duration.base), ease: easing.out } } }}>
      {children}
    </m.div>
  );
}
