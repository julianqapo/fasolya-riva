// cloud/functions/push-sender/message.ts — what a push notification says, in the receiver's language, and where tapping
// it opens (CLAUDE.md section 8: translated into the receiver's language; tapping it opens the order). Plain code, no
// server, so it is tested on its own (message.test.ts, run by npm run check).

export type Language = "en" | "ar" | "syr" | "ku";
export type Event = "online_order" | "order_done" | "order_cancelled" | "debt_question" | "debt_denied" | "paid_time_ends" | "debt_request";
export type Audience = "staff" | "owner" | "customer";
/** What push_batch sends for one notification (only what the text says). */
export type Data = { business?: string; bill?: number; order_type?: "takeaway" | "delivery" | "on_site"; lines?: number; reason?: string;
  amount?: number; currency?: string; days?: number };
export type Message = { title: string; body: string; url: string };

// numbers as the apps write them (shared/ui/i18n.ts LOCALE): Latin digits in every language
const LOCALE: Record<Language, string> = { ar: "ar-IQ-u-nu-latn", en: "en-IQ", syr: "ar-IQ-u-nu-latn", ku: "ckb-IQ-u-nu-latn" };
// the amount is a plain number (MONEY IS A NUMBER RULE), written as the apps write it (formatMoney): no decimals when whole,
// else 2 or 3
const money = (d: Data, l: Language) => {
  const n = Math.round((d.amount ?? 0) * 1000) / 1000, whole = Number.isInteger(n);
  return `${new Intl.NumberFormat(LOCALE[l], { minimumFractionDigits: whole ? 0 : 2, maximumFractionDigits: whole ? 0 : 3 }).format(n)} ${d.currency ?? ""}`.trim();
};

const W = {
  type: { takeaway: { en: "Takeaway", ar: "سفري", syr: "ܠܒܪ", ku: "بردن" }, delivery: { en: "Delivery", ar: "توصيل", syr: "ܡܡܛܝܢܘܬܐ", ku: "گەیاندن" },
    on_site: { en: "At a table", ar: "على طاولة", syr: "ܥܠ ܦܬܘܪܐ", ku: "لەسەر مێز" } },
  new_order: { en: "New online order", ar: "طلب جديد من التطبيق", syr: "ܛܠܒܐ ܚܕܬܐ ܡܢ ܬܘܠܦܢܐ", ku: "داواکارییەکی نوێ لە ئەپەوە" },
  dishes: { en: "{n} dishes · answer within 30 minutes", ar: "{n} أصناف · أجب خلال 30 دقيقة", syr: "{n} ܡܐܟܘܠܬ̈ܐ · ܦܢܝ ܒܓܘ 30 ܩܛܝܢ̈ܐ",
    ku: "{n} خواردن · لە ماوەی 30 خولەکدا وەڵام بدەرەوە" },
  ready_staff: { en: "Order ready", ar: "طلب جاهز", syr: "ܛܠܒܐ ܡܛܝܒ", ku: "داواکاری ئامادەیە" },
  ready_staff_body: { en: "Bill #{bill} · {type} is ready.", ar: "الفاتورة #{bill} · {type} جاهزة.", syr: "ܦܬܩܐ #{bill} · {type} ܡܛܝܒܐ.",
    ku: "پسوولەی #{bill} · {type} ئامادەیە." },
  ready: { en: "Your order is ready.", ar: "طلبك جاهز.", syr: "ܛܠܒܟ ܡܛܝܒ.", ku: "داواکارییەکەت ئامادەیە." },
  ready_delivery: { en: "Your order is ready and will be on its way soon.", ar: "طلبك جاهز وسيخرج إليك قريباً.",
    syr: "ܛܠܒܟ ܡܛܝܒ ܘܒܥܓܠ ܢܦܩ ܠܘܬܟ.", ku: "داواکارییەکەت ئامادەیە و بەم زووانە دێتە لات." },
  cancelled: { en: "Your order was cancelled: {reason}", ar: "أُلغي طلبك: {reason}", syr: "ܛܠܒܟ ܐܬܒܛܠ: {reason}", ku: "داواکارییەکەت هەڵوەشێندرایەوە: {reason}" },
  debt: { en: "Confirm or deny a debt of {amount} on bill #{bill}.", ar: "أكّد أو ارفض ديناً بقيمة {amount} على الفاتورة #{bill}.",
    syr: "ܫܪܪ ܐܘ ܟܦܘܪ ܚܘܒܐ ܕ{amount} ܥܠ ܦܬܩܐ #{bill}.", ku: "قەرزێکی {amount} لەسەر پسوولەی #{bill} پشتڕاست بکەرەوە یان ڕەتی بکەرەوە." },
  // 0235: a debt staff ask before the bill closes (DEBT CONFIRMED FIRST RULE); the bell on every page shows it
  asked: { en: "Confirm or deny a debt of {amount}. The bill stays open until you answer.",
    ar: "أكّد أو ارفض ديناً بقيمة {amount}. تبقى الفاتورة مفتوحة حتى تجيب.",
    syr: "ܫܪܪ ܐܘ ܟܦܘܪ ܚܘܒܐ ܕ{amount}. ܦܬܩܐ ܦܐܫ ܦܬܝܚܐ ܥܕܡܐ ܕܦܢܐ ܐܢܬ.",
    ku: "قەرزێکی {amount} پشتڕاست بکەرەوە یان ڕەتی بکەرەوە. پسوولەکە کراوە دەمێنێتەوە تا وەڵام دەدەیتەوە." },
  denied: { en: "A customer denied a debt", ar: "زبون رفض ديناً", syr: "ܙܒܘܢܐ ܟܦܪ ܚܘܒܐ", ku: "کڕیارێک قەرزێکی ڕەتکردەوە" },
  denied_body: { en: "Bill #{bill}: the customer says they do not owe it.", ar: "الفاتورة #{bill}: يقول الزبون إنه غير مدين بها.",
    syr: "ܦܬܩܐ #{bill}: ܙܒܘܢܐ ܐܡܪ ܕܠܐ ܚܐܒ.", ku: "پسوولەی #{bill}: کڕیار دەڵێت قەرزدار نییە." },
  ends: { en: "Your paid time ends in {days} days", ar: "ينتهي وقتك المدفوع خلال {days} أيام", syr: "ܙܒܢܟ ܦܪܝܥܐ ܫܠܡ ܒ{days} ܝܘܡ̈ܐ",
    ku: "کاتی پارەدراوت لە {days} ڕۆژدا تەواو دەبێت" },
  ends_one: { en: "Your paid time ends tomorrow", ar: "ينتهي وقتك المدفوع غداً", syr: "ܙܒܢܟ ܦܪܝܥܐ ܫܠܡ ܡܚܪ", ku: "کاتی پارەدراوت سبەی تەواو دەبێت" },
  ends_body: { en: "Pay to keep {business} on the cloud.", ar: "ادفع لتبقى {business} على السحابة.", syr: "ܦܪܘܥ ܕܢܦܘܫ {business} ܥܠ ܥܢܢܐ.",
    ku: "پارە بدە بۆ ئەوەی {business} لەسەر هەور بمێنێتەوە." },
} as const;

const fill = (s: string, v: Record<string, string | number | undefined>) => s.replace(/\{(\w+)\}/g, (_, k) => String(v[k] ?? ""));

/** The notification for one device: its title, its line, and the page tapping it opens (the staff app's or the customer
 *  app's own page, on the address the device subscribed from). */
export function messageFor(event: Event, audience: Audience, d: Data, l: Language): Message {
  const type = d.order_type ? W.type[d.order_type][l] : "";
  const v = { n: d.lines, bill: d.bill, type, reason: d.reason, amount: money(d, l), days: d.days, business: d.business };
  const business = d.business ?? "Fasolya";
  switch (event) {
    case "online_order": return { title: W.new_order[l], body: `${type} · ${fill(W.dishes[l], v)}`, url: "/online-orders/" };
    case "order_done": return audience === "customer"
      ? { title: business, body: (d.order_type === "delivery" ? W.ready_delivery : W.ready)[l], url: "/orders/" }
      : { title: W.ready_staff[l], body: fill(W.ready_staff_body[l], v), url: "/online-orders/" };
    case "order_cancelled": return { title: business, body: fill(W.cancelled[l], v), url: "/orders/" };
    // the customer app has no debts page: Account opens with its Debts window (account.logic.ts reads ?window=debts)
    case "debt_question": return { title: business, body: fill(W.debt[l], v), url: "/account?window=debts" };
    // the bell is on every page of the customer app, so Places opens with the question waiting in it
    case "debt_request": return { title: business, body: fill(W.asked[l], v), url: "/" };
    case "debt_denied": return { title: W.denied[l], body: fill(W.denied_body[l], v), url: "/customers/" };
    case "paid_time_ends": return { title: d.days === 1 ? W.ends_one[l] : fill(W.ends[l], v), body: fill(W.ends_body[l], v), url: "/settings/" };
  }
}

/** The push service's answer for a device: gone (forget it), sent, try later, or refused. Refused (400, 401, 403,
 *  413…) will not get better by trying again, so it is not retried; but it is never counted as sent: the sender logs it
 *  for the developer (PUSH_REFUSED). Example: a phone that turned push on with an old VAPID key is refused (403) on
 *  every notification; counted as sent, it was lost with no trace. A 403 never forgets the device: Apple also answers
 *  403 when our own key is wrong, and forgetting then would turn push off on every phone at once.
 *  No status at all: nobody answered (no_answer). The device may have it already, so it gets one more try only (settle). */
export function outcome(status: number | undefined): "gone" | "sent" | "later" | "refused" | "no_answer" {
  if (status === undefined) return "no_answer";
  if (status === 404 || status === 410) return "gone";
  if (status >= 200 && status < 300) return "sent";
  return status === 429 || status >= 500 ? "later" : "refused";
}

/** The status of a send that failed; none when nobody answered. A push service never reached (no network, no such name) is a
 *  503: the device surely has nothing, so it is tried again as a busy one is. */
export function statusOf(e: unknown): number | undefined {
  const { statusCode, code } = e as { statusCode?: number; code?: string };
  return statusCode ?? (["ENOTFOUND", "EAI_AGAIN", "ECONNREFUSED", "ENETUNREACH", "EHOSTUNREACH"].includes(code ?? "") ? 503 : undefined);
}

/** What one device is sent, as text. tag: the same for every try of one notification, so a second one takes the first one's
 *  place on the screen (public/sw.js). Why: an answer that comes late counts as none, though the phone has it; sent again
 *  without a tag, Sara's phone rang twice for one "Your order is ready". */
export function payloadFor(row: { id_business: number; id: number; event: Event; audience: Audience; data: Data }, l: Language): string {
  return JSON.stringify({ ...messageFor(row.event, row.audience, row.data, l), tag: `${row.id_business}-${row.id}` });
}

/** How many notifications one push_batch takes. The sender works them one after another, each up to ANSWER_MS, and must be
 *  done before their claim ends (2 minutes, push_batch): 5 take 50 seconds at most. Why: 50 were taken at once; with a slow
 *  push service the last ones' claim ended first, a second run took them too, and those phones rang twice. */
export const BATCH = 5;

/** What the database is told about one notification, from its devices' answers. later: a device must still be tried, so
 *  the row is not marked sent (push_later notes `handled` and push_batch brings the others again 2 minutes later); handled:
 *  the devices that need no second try (they have it, or were refused or are gone); gone: those to forget.
 *  again: this was not the row's first try (push_batch). A device that gave no answer waits after the first try only, then
 *  it counts as handled: it may well have it, and it was sent the same one every 2 minutes for a day (2026-12-23).
 *  Why (2026-12-23): the row waited only when every device answered "later"; with one device sent it was marked sent.
 *  Example: "Your order is ready" reaches Sara's tablet at home, the push service is busy for the phone in her pocket,
 *  and the phone never rang. */
export function settle(answers: { endpoint: string; o: ReturnType<typeof outcome> }[], again: boolean): { later: boolean; handled: string[]; gone: string[] } {
  const waits = (a: { o: ReturnType<typeof outcome> }) => a.o === "later" || (a.o === "no_answer" && !again);
  return { later: answers.some(waits), handled: answers.filter((a) => !waits(a)).map((a) => a.endpoint),
    gone: answers.filter((a) => a.o === "gone").map((a) => a.endpoint) };
}

/** How long one device's push service has to answer. */
export const ANSWER_MS = 10_000;
/** One send, given up after ANSWER_MS with no status: no answer. Why: without it one address that never answered held up its whole
 *  batch, other businesses' notifications too, until the cloud stopped the function. */
export async function inTime<T>(send: Promise<T>, ms = ANSWER_MS): Promise<T> {
  let late: ReturnType<typeof setTimeout> | undefined;
  try {
    return await Promise.race([send, new Promise<never>((_, no) => {
      late = setTimeout(() => no(new Error("the push service did not answer in time")), ms);
    })]);
  } finally { clearTimeout(late); }
}

/** The sender's key, compared in constant time (only wake_push_sender knows it). */
export function sameKey(given: string | null, expected: string | undefined): boolean {
  if (!given || !expected || given.length !== expected.length) return false;
  let d = 0;
  for (let i = 0; i < given.length; i++) d |= given.charCodeAt(i) ^ expected.charCodeAt(i);
  return d === 0;
}
