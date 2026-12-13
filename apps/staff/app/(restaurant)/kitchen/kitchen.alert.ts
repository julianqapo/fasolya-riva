// apps/staff/app/(restaurant)/kitchen/kitchen.alert.ts — the new-order alert of the Kitchen (owner, 2026-12-13): when a new
// dish of a section this screen shows arrives, the screen flashes softly for a few seconds and plays a short chime.
// Each device remembers its own choice (sound on or off, flash on or off, how long the flash lasts), since the grill's
// screen and the bar's tablet sit in different places. Browsers play no sound before the person has touched the page
// once; until then the Kitchen shows "Tap to turn on sound". Kept apart from the logic hook so its test runs alone.
// Why: a cook with their back to the screen misses a new ticket that only appears on it.

export type AlertSettings = { sound: boolean; flash: boolean; seconds: number };
/** How long the flash may last, in seconds: the choices in the alert window. */
export const FLASH_SECONDS = [2, 3, 5] as const;
export const ALERT_DEFAULT: AlertSettings = { sound: true, flash: true, seconds: 3 };

/** What this device remembers ("" or anything broken: the default). */
export function readAlert(stored: string): AlertSettings {
  try {
    const v = JSON.parse(stored) as Partial<AlertSettings>;
    return {
      sound: typeof v.sound === "boolean" ? v.sound : ALERT_DEFAULT.sound,
      flash: typeof v.flash === "boolean" ? v.flash : ALERT_DEFAULT.flash,
      seconds: (FLASH_SECONDS as readonly number[]).includes(v.seconds as number) ? (v.seconds as number) : ALERT_DEFAULT.seconds,
    };
  } catch { return { ...ALERT_DEFAULT }; }
}

/** The dishes that arrived since the list was last read. The first read of the page alerts nothing (those dishes were
 *  already waiting), and a dish seen once never alerts again, even if it leaves the list and comes back. */
export function newDishes(seen: ReadonlySet<number> | null, ids: readonly number[]): number[] {
  return seen === null ? [] : ids.filter((id) => !seen.has(id));
}

// ---- the chime: two soft tones made by the browser, no sound file to load ----
let audio: AudioContext | null = null;

/** True when this screen may play the chime now. */
export function soundReady(): boolean {
  if (audio) return audio.state === "running";
  const activation = (navigator as Navigator & { userActivation?: { hasBeenActive: boolean } }).userActivation;
  return activation ? activation.hasBeenActive : false;
}

/** Called from a tap: lets the browser play sound on this page from now on. False when it still refuses. */
export async function unlockSound(): Promise<boolean> {
  try {
    const Ctx = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
    if (!Ctx) return false;
    audio ??= new Ctx();
    if (audio.state !== "running") await audio.resume();
    return audio.state === "running";
  } catch { return false; }
}

/** Plays the chime. False when the browser refuses (no tap on this page yet). */
export function chime(): boolean {
  try {
    if (!audio || audio.state !== "running") return false;
    const start = audio.currentTime;
    for (const [i, freq] of [880, 1320].entries()) {
      const osc = audio.createOscillator(), gain = audio.createGain();
      const at = start + i * 0.18;
      osc.type = "sine";
      osc.frequency.value = freq;
      gain.gain.setValueAtTime(0.0001, at);
      gain.gain.exponentialRampToValueAtTime(0.25, at + 0.02);
      gain.gain.exponentialRampToValueAtTime(0.0001, at + 0.35);
      osc.connect(gain).connect(audio.destination);
      osc.start(at);
      osc.stop(at + 0.4);
    }
    return true;
  } catch { return false; }
}
