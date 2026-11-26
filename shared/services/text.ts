// shared/services/text.ts — a name the business writes in its languages (a product, a menu section: stored as
// {"en": …, "ar": …, "syr": …, "ku": …} in the database). The app shows the user's language, or another one the
// business filled in, never nothing.
export type LocalText = Partial<Record<"en" | "ar" | "syr" | "ku", string>>;

/** The text in `language`, else Arabic, else English, else any filled language. */
export function pickText(text: LocalText | string | null | undefined, language: string): string {
  if (!text) return "";
  if (typeof text === "string") return text;
  const t = text as Record<string, string | undefined>;
  return t[language] || t.ar || t.en || Object.values(t).find(Boolean) || "";
}
