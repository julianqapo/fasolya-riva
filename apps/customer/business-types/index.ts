// apps/customer/business-types/index.ts — every business type the customer app can show, by business_type.name.
// Adding a type = its file here + one line below (CLAUDE.md, Adding a new business type). A type not listed yet shows
// "not open in the app yet" on its page.
import { restaurant } from "./restaurant.ts";

export const BUSINESS_TYPES = { restaurant } as const;
export type CustomerType = keyof typeof BUSINESS_TYPES;
export const typeOf = (name: string) => (name in BUSINESS_TYPES ? BUSINESS_TYPES[name as CustomerType] : null);
