// shared/services/zone.ts — the business's own time zone (business.timezone, set at sign-up), for every staff screen:
// times are shown and "today" is counted in it, never in the device's. Why: an owner in Toronto who opens Reports for
// their Erbil restaurant must see Erbil's day; on the device's clock, a 10 pm Erbil bill fell on the wrong day.
// The session sets it once at login (setBusinessZone); until then, and on the login page, the device's zone is used.

/** The device's own time zone: only for choosing a business's zone at sign-up, and before anyone is signed in. */
export const deviceZone = () => Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";

let zone: string | null = null;
/** Called by the session when someone signs in (and with null when they sign out). */
export function setBusinessZone(tz: string | null) { zone = tz; }
/** The signed-in business's time zone (IANA name, e.g. "Asia/Baghdad"). */
export const businessZone = () => zone ?? deviceZone();

/** A moment's calendar date and clock time as they read in `tz`. */
export function zonedParts(d: Date, tz: string) {
  const f = new Intl.DateTimeFormat("en-US", { timeZone: tz, hourCycle: "h23", year: "numeric", month: "2-digit", day: "2-digit",
    hour: "2-digit", minute: "2-digit", second: "2-digit" });
  const p = Object.fromEntries(f.formatToParts(d).map((x) => [x.type, x.value]));
  return { y: +p.year, m: +p.month, d: +p.day, h: +p.hour, min: +p.minute, s: +p.second };
}

/** The moment when the clock in `tz` reads that date and time (month 1–12; days past the month's end roll over).
 *  Works out the zone's offset at that moment, twice, so a daylight-saving change is followed. */
export function zonedTime(y: number, m: number, d: number, h: number, min: number, tz: string): Date {
  const wanted = Date.UTC(y, m - 1, d, h, min);
  let t = wanted;
  for (let i = 0; i < 2; i++) {
    const p = zonedParts(new Date(t), tz);
    t += wanted - Date.UTC(p.y, p.m - 1, p.d, p.h, p.min, p.s);
  }
  return new Date(t);
}

/** Midnight of the day `now` falls on in `tz`, moved by `addDays` whole days. */
export function startOfDay(now: Date, tz: string, addDays = 0): Date {
  const p = zonedParts(now, tz);
  return zonedTime(p.y, p.m, p.d + addDays, 0, 0, tz);
}

/** "2026-11-27" and "21:00": a moment as the date and time fields show it in `tz`. */
const pad2 = (n: number) => String(n).padStart(2, "0");
export const dateField = (d: Date, tz: string) => { const p = zonedParts(d, tz); return `${p.y}-${pad2(p.m)}-${pad2(p.d)}`; };
export const timeField = (d: Date, tz: string) => { const p = zonedParts(d, tz); return `${pad2(p.h)}:${pad2(p.min)}`; };
/** The moment a date field and a time field mean in `tz`; null when either is not filled in. */
export function fromFields(date: string, time: string, tz: string): Date | null {
  const a = /^(\d{4})-(\d{2})-(\d{2})$/.exec(date), b = /^(\d{2}):(\d{2})$/.exec(time);
  return a && b ? zonedTime(+a[1], +a[2], +a[3], +b[1], +b[2], tz) : null;
}
