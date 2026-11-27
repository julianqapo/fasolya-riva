"use client";
// shared/ui/components/HelpButton.tsx — the "?" of every page, always in the top corner at the reading end of the screen
// (CLAUDE.md section 7, HELP IN THE CORNER): wherever a page puts it, its own style fixes it there. Tapped,
// the icon turns, then the help modal opens from it with only what matters (owner, 2026-11-27): what the page is for in
// one line, at most 3 steps, at most 2 things good to know, and the page's buttons folded behind one row; each button
// opens its own explanation on top (a sub-modal), with a red warning if it cannot be undone.
// Until its help has been opened once on this device, the "?" gently pulses (ui-instructions.txt section 6).
// The button is drawn straight on the page's body (a portal), not where the page puts it. Why: a fixed button inside a
// part that moves (a page sliding in, a card settling) is fixed to that part instead of the screen, so the "?" rode
// along with every page change and jumped back when it ended.
import { useRef, useState, useSyncExternalStore } from "react";
import { createPortal } from "react-dom";
import { m } from "motion/react";
import { CircleHelp, ChevronRight, ChevronLeft, ChevronDown, TriangleAlert } from "lucide-react";
import { Icon } from "./Icon.tsx";
import { useStored } from "../stored.ts";
import { Modal } from "./Modal.tsx";
import { Reveal } from "./Reveal.tsx";
import type { HelpEntry, PageHelp } from "../help.ts";
import { duration, easing } from "../motion.ts";
import styles from "./Help.module.css";

type T = (key: string) => string;

export function HelpButton({ help, t, rtl }: { help: PageHelp; t: T; rtl: boolean }) {
  const ref = useRef<HTMLButtonElement>(null);
  const [open, setOpen] = useState(false);
  const [turns, setTurns] = useState(0);
  const [seen, setSeen] = useStored(`fasolya:help-seen:${help.page}`, "0");
  const [showButtons, setShowButtons] = useState(false);
  const [entry, setEntry] = useState<{ e: HelpEntry; from: DOMRect } | null>(null);
  const Next = rtl ? ChevronLeft : ChevronRight;   // points the reading direction

  // the portal needs the browser's document; the static build draws the button on the first frame in the browser
  const mounted = useSyncExternalStore(() => () => {}, () => true, () => false);

  return (
    <>
      {mounted && createPortal(<m.button ref={ref} type="button" className={[styles.button, seen !== "1" && styles.pulse].filter(Boolean).join(" ")} aria-label={t(help.title)} data-help="page-help"
        animate={{ rotate: turns * 180 }} transition={{ duration: duration.base / 1000, ease: easing.out }}
        onClick={() => { setTurns((n) => n + 1); setOpen(true); setSeen("1"); }}>
        <Icon icon={CircleHelp} />
      </m.button>, document.body)}

      <Modal open={open} onClose={() => setOpen(false)} title={t(help.title)} icon={CircleHelp} context={t("help.context")}
        closeLabel={t("close")} origin={ref.current?.getBoundingClientRect()}>
        <p className={styles.purpose}>{t(help.purpose)}</p>
        <Section title={t("help.how")} items={help.steps.map(t)} ordered />
        <Section title={t("help.notes")} items={help.notes.map(t)} className={styles.notes} />
        {/* the buttons are there for whoever looks for one, folded so they never crowd the window */}
        <div className={styles.section}>
          <button type="button" className={styles.fold} aria-expanded={showButtons} onClick={() => setShowButtons((v) => !v)}>
            <span>{t("help.buttons")} <span className={styles.count}>{help.buttons.length}</span></span>
            <m.span className={styles.chevron} animate={{ rotate: showButtons ? 180 : 0 }}><Icon icon={ChevronDown} /></m.span>
          </button>
          <Reveal show={showButtons}>
            <div className={styles.buttons}>
              {help.buttons.map((b) => (
                <button key={b.id} type="button" className={styles.entry}
                  onClick={(ev) => setEntry({ e: b, from: ev.currentTarget.getBoundingClientRect() })}>
                  <span>{t(b.title)}</span>
                  <Icon icon={Next} />
                </button>
              ))}
            </div>
          </Reveal>
        </div>
      </Modal>

      <Modal open={entry !== null} onClose={() => setEntry(null)} title={entry ? t(entry.e.title) : ""} icon={CircleHelp}
        context={t(help.title)} back={{ label: t("back"), onBack: () => setEntry(null) }} closeLabel={t("close")}
        origin={entry?.from}>
        {entry && (
          <>
            <div className={styles.section}><p>{t(entry.e.summary)}</p></div>
            <Section title={t("help.how")} items={entry.e.steps.map(t)} ordered />
            {(entry.e.warnings ?? []).map((w) => (
              <div key={w} className={styles.warning} role="note"><Icon icon={TriangleAlert} />{t(w)}</div>
            ))}
          </>
        )}
      </Modal>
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
