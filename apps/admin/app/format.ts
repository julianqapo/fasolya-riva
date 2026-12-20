// apps/admin/app/format.ts — how the admin app writes a time, a date and a file size, in the language on screen. Times are
// in this device's own time zone: an admin watches businesses in every zone, and "3 minutes ago" must mean their own now.
import { formatDateTime, formatMoney, formatNumber, type Language } from "@fasolya/ui/i18n";

type T = (key: string, vars?: Record<string, string | number>) => string;
const zone = () => Intl.DateTimeFormat().resolvedOptions().timeZone;

/** "20 Dec, 14:05", or the words for "never" when there is no time (NO BLANK VALUES). */
export const when = (iso: string | null, language: Language, t: T) => (iso
  ? formatDateTime(new Date(iso), language, zone(), { day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hourCycle: "h23" })
  : t("never"));
/** "20 Dec 2026". */
export const day = (iso: string | null, language: Language, t: T) => (iso
  ? formatDateTime(new Date(iso), language, zone(), { day: "numeric", month: "short", year: "numeric" }) : t("never"));
/** "3.4 MB". */
export const size = (bytes: number, language: Language) => {
  const mb = bytes / 1024 / 1024;
  return mb >= 1024 ? `${formatNumber(mb / 1024, language, 1)} GB` : `${formatNumber(mb, language, 1)} MB`;
};
/** A plan's monthly price: the plan and its months keep it in cents of its currency (subscription_plan.fee), the one amount
 *  kept in cents; shown as money, "25 USD". */
export const price = (cents: number, currency: string, language: Language) => formatMoney(cents / 100, currency, language);
