// cloud/functions/admin-alert-sender/message.ts — what an admin alert says (ADMIN ALERT RULE, sql/RULES.md): the push to an
// admin's device in that device's language, and the email to every alert address in English and Arabic, with only the
// problem, the business, the error code and how often, and a link to the admin app's Alerts page. Never a customer's or a
// business's data beyond its name. Plain code, no server, so it is tested on its own (message.test.ts, run by npm run check).
// The names of the kinds are the admin app's own words (apps/admin/app/i18n, "alert.<kind>"); the test checks they match.

export type Language = "en" | "ar" | "syr" | "ku";
export type Kind = "critical_error" | "shop_pc_silent" | "sync_stuck" | "nightly_job_missed" | "push_not_sent" | "backup_missing";
/** One alert as admin_alert_batch gives it. */
export type Alert = { id: number; kind: Kind; business: string | null; slug: string | null; ref: string | null; times: number;
  first_at: string; email: boolean; push: boolean; emails: string[];
  devices: { endpoint: string; p256dh: string; auth: string; language: Language }[] };

/** The admin app's Alerts page: the push opens it on the admin's own app, the email links to it. */
export const ALERTS_PATH = "/alerts/";
export const ADMIN_ADDRESS = "https://admin.fasolya.com";   // the live admin app; the development project names its copy (ADMIN_APP_URL)

export const KIND: Record<Kind, Record<Language, string>> = {
  critical_error: { en: "Critical error", ar: "خطأ حرج", syr: "ܦܘܕܐ ܪܒܐ", ku: "هەڵەی گەورە" },
  shop_pc_silent: { en: "Shop PC silent", ar: "حاسوب محل صامت", syr: "ܡܚܫܒܢܐ ܕܚܢܘܬܐ ܫܬܝܩܐ", ku: "کۆمپیوتەری دوکان بێدەنگە" },
  sync_stuck: { en: "Sync stuck", ar: "المزامنة متوقفة", syr: "ܫܘܘܝܐ ܩܝܡܐ", ku: "هاوکاتکردن وەستاوە" },
  nightly_job_missed: { en: "Night job missed", ar: "فات العمل الليلي", syr: "ܥܒܕܐ ܕܠܠܝܐ ܠܐ ܪܗܛ", ku: "کاری شەو نەکرا" },
  push_not_sent: { en: "Push not sent", ar: "لم يُرسل الإشعار", syr: "ܡܘܕܥܢܘܬܐ ܠܐ ܐܫܬܕܪܬ", ku: "ئاگادارکردنەوە نەنێردرا" },
  backup_missing: { en: "Backup missing", ar: "النسخة الاحتياطية مفقودة", syr: "ܢܘܣܚܐ ܕܢܛܪܬܐ ܠܝܬ", ku: "پاشەکەوت نییە" },
};
// the admin app's "alert.everywhere": an alert of no business (a missing backup, a customer's own account)
export const NO_BUSINESS: Record<Language, string> = { en: "Not one business", ar: "ليس لعمل واحد", syr: "ܠܐ ܕܚܕ ܥܒܕܐ", ku: "هی یەک بزنس نییە" };
const TIMES: Record<Language, string> = { en: "{n} times", ar: "{n} مرة", syr: "{n} ܙܒܢ̈ܐ", ku: "{n} جار" };
const LOCALE: Record<Language, string> = { ar: "ar-IQ-u-nu-latn", en: "en-IQ", syr: "ar-IQ-u-nu-latn", ku: "ckb-IQ-u-nu-latn" };

/** The one line under the title: where, the code, how often (only what is there). */
function line(a: Alert, l: Language): string {
  const parts = [a.business ?? NO_BUSINESS[l]];
  if (a.ref) parts.push(a.ref);
  if (a.times > 1) parts.push(TIMES[l].replace("{n}", new Intl.NumberFormat(LOCALE[l]).format(a.times)));
  return parts.join(" · ");
}

/** The push for one device: the kind as its title, where and what as its line, the Alerts page as the page it opens. */
export function pushFor(a: Alert, l: Language): { title: string; body: string; url: string } {
  return { title: KIND[a.kind][l], body: line(a, l), url: ALERTS_PATH };
}

const esc = (s: string) => s.replace(/[&<>"']/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c]!);

/** The email: English then Arabic (Fasolya's team reads one of the two), plain text and the same as simple HTML. `admin` is
 *  the admin app it links to: the development project's alerts open admin-dev.fasolya.com, never the live one's data. */
export function emailFor(a: Alert, admin = ADMIN_ADDRESS): { subject: string; text: string; html: string } {
  const link = admin + ALERTS_PATH;
  const subject = `Fasolya: ${KIND[a.kind].en} · ${line(a, "en")}`;
  const text = `${KIND[a.kind].en}\n${line(a, "en")}\n\n${KIND[a.kind].ar}\n${line(a, "ar")}\n\n${link}\n`;
  const html = `<p><strong>${esc(KIND[a.kind].en)}</strong><br>${esc(line(a, "en"))}</p>`
    + `<p dir="rtl"><strong>${esc(KIND[a.kind].ar)}</strong><br>${esc(line(a, "ar"))}</p>`
    + `<p><a href="${link}">${link}</a></p>`;
  return { subject: subject.slice(0, 200), text, html };
}

/** Resend's answer to one batch: sent, worth trying again on the next wake (busy, down), or refused for good. */
export function emailOutcome(status: number): "sent" | "later" | "refused" {
  if (status >= 200 && status < 300) return "sent";
  return status === 429 || status >= 500 ? "later" : "refused";
}
