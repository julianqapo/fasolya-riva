"use client";
// shared/ui/components/HelpButton.tsx — the "?" of every page, always the last thing in the page's top bar, at its reading
// end (CLAUDE.md section 7, HELP AT THE END OF THE TOP BAR): pages hand it to the shell (headerActions), which puts it there. Tapped,
// the icon turns, then the help modal opens from it with only what matters (owner, 2026-11-27): what the page is for in
// one line, at most 3 steps, at most 2 things good to know, and the page's buttons folded behind one row; each button
// opens its own explanation on top (a sub-modal), with a red warning if it cannot be undone.
// Until its help has been opened once on this device, the "?" gently pulses (ui-instructions.txt section 6).
// inWindow: the "?" of a window (owner, 2026-12-08: "one that explains everything becomes overwhelming"): the shared Modal
// puts it in every window's header, just before Close; its help is that window's only, opens with Back to the window,
// and never pulses (the page's "?" already taught where help is).
// A page whose help is questions (help.questions; owner, 2026-12-13) opens the HelpPanel instead: a panel that floats over
// the page and its windows, can be dragged and resized, and stays open while the person follows its steps.
// It sits in the top bar, which stays put when the page changes (only the page's content slides), so the "?" never rides
// along with a page animation. (Replaced 2026-11-27: fixed in the screen's corner, drawn on the body through a portal.)
import { useViewOnly } from "../view-only.ts";
import { useRef, useState } from "react";
import { m } from "motion/react";
import { BookOpen, CircleHelp, ChevronRight, ChevronLeft, ChevronDown, TriangleAlert } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { useStored } from "../stored.ts";
import { Modal } from "./Modal.tsx";
import { HelpPanel } from "./HelpPanel.tsx";
import { Reveal } from "./Reveal.tsx";
import type { HelpEntry, PageHelp } from "../help.ts";
import { duration, easing } from "../motion.ts";
import styles from "./Help.module.css";

type T = (key: string) => string;

// className: an app may size and colour the "?" like the other buttons of its top bar (the customer app: as designed)
export function HelpButton({ help, t, rtl, className, inWindow = false }: { help: PageHelp; t: T; rtl: boolean; className?: string; inWindow?: boolean }) {
  const ref = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const [turns, setTurns] = useState(0);
  const [seen, setSeen] = useStored(`fasolya:help-seen:${help.page}`, "0");
  const [showButtons, setShowButtons] = useState(false);
  const [entry, setEntry] = useState<{ e: HelpEntry; from: DOMRect } | null>(null);
  const listed = help.buttons.filter((b): b is HelpEntry => !!b.title && !b.unlisted);   // a mark (HelpMark) has no words to list   // a button that opens a window, or is plain, is not listed
  const Next = rtl ? ChevronLeft : ChevronRight;   // points the reading direction
  const viewOnly = useViewOnly();   // a view-only screen says, in its help too, where changes are made

  return (
    <>
      <m.button ref={ref} type="button" className={[styles.button, inWindow ? styles.inWindow : seen !== "1" && styles.pulse, className].filter(Boolean).join(" ")} aria-label={t(help.title)} data-help="page-help"
        animate={{ rotate: turns * 360 }} transition={{ duration: duration.base / 1000, ease: easing.out }}
        aria-expanded={help.questions ? open : undefined}
        onClick={() => { setTurns((n) => n + 1); setOpen((v) => help.questions ? !v : true); if (!inWindow) setSeen("1"); }}>
        <Icon icon={CircleHelp} size={inWindow ? 17 : undefined} />
      </m.button>

      {help.questions ? <HelpPanel open={open} onClose={() => { setOpen(false); ref.current?.focus(); }} help={help} t={t} rtl={rtl} /> : <>

      <Modal open={open} onClose={() => setOpen(false)} title={t(help.title)} icon={BookOpen} context={t(inWindow ? "help.window_context" : "help.context")}
        back={inWindow ? { label: t("back"), onBack: () => setOpen(false) } : undefined}
        closeLabel={t("close")} origin={ref.current?.getBoundingClientRect()} help={null}>
        <p className={styles.purpose}>{t(help.purpose)}</p>
        {viewOnly && <p className={styles.viewOnly} role="note">{t("help.view_only")}</p>}
        <Section title={t("help.how")} items={help.steps.map(t)} ordered />
        <Section title={t("help.notes")} items={help.notes.map(t)} className={styles.notes} />
        {/* the buttons are there for whoever looks for one, folded so they never crowd the window */}
        {listed.length > 0 && <div className={styles.section}>
          <button type="button" className={styles.fold} aria-expanded={showButtons} onClick={() => setShowButtons((v) => !v)}>
            <span>{t(inWindow ? "help.window_buttons" : "help.buttons")} <span className={styles.count}>{listed.length}</span></span>
            <m.span className={styles.chevron} animate={{ rotate: showButtons ? 180 : 0 }}><Icon icon={ChevronDown} /></m.span>
          </button>
          <Reveal show={showButtons}>
            <div className={styles.buttons}>
              {listed.map((b) => (
                <button key={b.id} type="button" className={styles.entry}
                  onClick={(ev) => setEntry({ e: b, from: ev.currentTarget.getBoundingClientRect() })}>
                  <span>{t(b.title)}</span>
                  <Icon icon={Next} />
                </button>
              ))}
            </div>
          </Reveal>
        </div>}
      </Modal>

      <Modal open={entry !== null} onClose={() => setEntry(null)} title={entry ? t(entry.e.title) : ""} icon={BookOpen}
        context={t(help.title)} back={{ label: t("back"), onBack: () => setEntry(null) }} closeLabel={t("close")}
        origin={entry?.from} help={null}>
        {entry && (
          <>
            <div className={styles.section}><p>{t(entry.e.summary)}</p></div>
            {viewOnly && <p className={styles.viewOnly} role="note">{t("help.view_only")}</p>}
            <Section title={t("help.how")} items={entry.e.steps.map(t)} ordered />
            {(entry.e.warnings ?? []).map((w) => (
              <div key={w} className={styles.warning} role="note"><Icon icon={TriangleAlert} />{t(w)}</div>
            ))}
          </>
        )}
      </Modal>
      </>}
    </>
  );
}

function Section({ title, items, ordered, className }: { title: string; items: string[]; ordered?: boolean; className?: string }) {
  if (items.length === 0) return null;
  const List = ordered ? "ol" : "ul";
  return (
    <div className={[styles.section, className].filter(Boolean).join(" ")}>
      <h3>{title}</h3>
      <List>{items.map((i) => <li key={i}>{i}</li>)}</List>
    </div>
  );
}
