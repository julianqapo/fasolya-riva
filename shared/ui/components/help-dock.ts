// shared/ui/components/help-dock.ts — the help panel and the windows (Modal) side by side (CLAUDE.md section 7, HELP IS
// QUESTIONS; owner, 2026-12-13: "when I open any window while the help is open, arrange both side by side, so I read one
// and do it in the other"). A tiny store, like modal-stack.ts: the open help panel says how wide it wants to be and on which
// side it sits; each open window says its full width; both work out the same arrangement with dockLayout. On a phone the
// help sheet goes to the top of the screen instead, and the window, a sheet at the bottom, ends under it.
type Listener = () => void;
/** sheet: on a phone, the help sheet's height at the top of the screen while a window is open (0: none), so the window
 *  ends under it. */
export type Dock = { panel: { w: number; side: 1 | -1; sheet?: number } | null; modals: Record<string, number> };

let state: Dock = { panel: null, modals: {} };
const listeners = new Set<Listener>();
const emit = () => listeners.forEach((l) => l());

export const helpDock = {
  setPanel(panel: Dock["panel"]) {
    if (panel?.w === state.panel?.w && panel?.side === state.panel?.side && panel?.sheet === state.panel?.sheet) return;
    state = { ...state, panel }; emit();
  },
  setModal(id: string, full: number | null) {
    const modals = { ...state.modals };
    if (full === null) delete modals[id]; else modals[id] = full;
    state = { ...state, modals }; emit();
  },
  snapshot() { return state; },
  subscribe(l: Listener) { listeners.add(l); return () => { listeners.delete(l); }; },
};

const EDGE = 16;   // from the screen's edges
const GAP = 16;    // between the window and the panel
const MIN_PANEL = 280;
const MIN_WINDOW = 320;

/** The window and the help panel side by side, centred together on the screen: the window keeps its full width when it
 *  can, the panel gives way down to 280px; null when the screen is too narrow for both (then nothing moves). side 1: the
 *  panel on the right. Returns the window's width and its shift from the centre, and the panel's width and left edge. */
export function dockLayout(vw: number, windowFull: number, panelW: number, side: 1 | -1) {
  const avail = vw - 2 * EDGE - GAP;
  const mw = Math.min(windowFull, avail - MIN_PANEL);
  if (mw < MIN_WINDOW) return null;
  const pw = Math.min(panelW, avail - mw);
  const start = (vw - (mw + GAP + pw)) / 2;
  const windowLeft = side === 1 ? start : start + pw + GAP;
  return { windowW: mw, dx: windowLeft + mw / 2 - vw / 2, panelW: pw, panelX: side === 1 ? start + mw + GAP : start };
}
