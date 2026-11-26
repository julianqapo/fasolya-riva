// apps/staff/app/login/login.business.ts — what the "Create your business" step needs that is not on screen: the base
// currencies to choose from, the link name suggested from the business's name, and the same link-name rule the
// database holds (register_business, SLUG RULE), so a wrong one is shown before sending. Its own file so it is tested.

/** The base currencies offered at sign-up (code, symbol, decimal places: CURRENCY RULE). */
export const CURRENCIES = [
  { code: "IQD", symbol: "IQD", decimals: 0 }, { code: "USD", symbol: "$", decimals: 2 }, { code: "EUR", symbol: "€", decimals: 2 },
  { code: "SAR", symbol: "SAR", decimals: 2 }, { code: "AED", symbol: "AED", decimals: 2 }, { code: "KWD", symbol: "KWD", decimals: 3 },
  { code: "JOD", symbol: "JOD", decimals: 3 }, { code: "TRY", symbol: "₺", decimals: 2 }, { code: "GBP", symbol: "£", decimals: 2 },
  { code: "CAD", symbol: "CA$", decimals: 2 },
] as const;

/** The time zones offered (the device's own is added first when it is not one of them). */
export const TIME_ZONES = ["Asia/Baghdad", "Asia/Riyadh", "Asia/Dubai", "Asia/Kuwait", "Asia/Amman", "Europe/Istanbul",
  "Europe/London", "Europe/Berlin", "America/Toronto", "America/New_York"];

/** Names a customer page already uses (SLUG RULE: register_business refuses them). */
const RESERVED = ["login", "logout", "signup", "account", "orders", "settings", "help", "offline"];

/** A link name suggested from the business's name: lowercase English letters and digits joined by hyphens; empty when
 *  the name has none (an Arabic name: the owner writes one). */
export function suggestSlug(name: string): string {
  return name.toLowerCase().normalize("NFKD").replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 40).replace(/-+$/, "");
}

/** The database's rule: 3 to 40 lowercase English letters, digits and hyphens, starting with a letter, not ending in a
 *  hyphen, and not a reserved name. */
export function slugOk(slug: string): boolean {
  return /^[a-z][a-z0-9-]{1,38}[a-z0-9]$/.test(slug) && !RESERVED.includes(slug);
}
