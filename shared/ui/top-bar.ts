// shared/ui/top-bar.ts — the sum the shared AppShell uses to know whether its top bar's parts fit on one line again
// (HELP AT THE END OF THE TOP BAR, CLAUDE.md section 6): kept apart from the component so a test can try it with real numbers.

/** Whether the parts fit on one line: their widths, plus a gap between every two items of the line (the empty spacer is an
 *  item too, though it has no width), plus the bar's padding, with 2px to spare (widths are rounded, and a line that only
 *  just fits would flicker). Why the spacer counts: left out, the sum came 16px short and the bar swapped between one line
 *  and two without end (Online orders in Arabic at 820, 2026-12-07). */
export function fitsOneLine(widths: number[], items: number, gap: number, padding: number, room: number): boolean {
  const need = widths.reduce((n, w) => n + w, 0) + gap * Math.max(0, items - 1) + padding;
  return need + 2 <= room;
}
