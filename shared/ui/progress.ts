// shared/ui/progress.ts — the time left a progress bar shows (shared/ui/components/ProgressBar.tsx), on its own so it is
// tested without a screen: the speed since the screen first saw the count, and the words for it.
import { formatNumber, type Language } from "./i18n.ts";

/** The arithmetic of useTimeLeft, on its own so it is tested without a screen. */
export function timeLeft(from: { at: number; done: number }, to: { at: number; done: number }, total: number): number | null {
  const seconds = (to.at - from.at) / 1000, moved = to.done - from.done;
  if (to.done >= total) return 0;
  if (seconds < 3 || moved <= 0) return null;
  return Math.ceil(((total - to.done) / moved) * seconds);
}

/** "Less than a minute left", "About 4 min left", "About 2 hours left", or "Working out the time left…". */
export function timeLeftText(t: (k: string, v?: Record<string, string | number>) => string, seconds: number | null, language: Language) {
  if (seconds === null) return t("progress.working_out");
  if (seconds < 60) return t("progress.less_than_minute");
  if (seconds < 90 * 60) return t("progress.minutes", { n: formatNumber(Math.round(seconds / 60), language) });
  return t("progress.hours", { n: formatNumber(Math.round(seconds / 3600), language) });
}

