// apps/staff/business-types/index.ts — every business type this staff app has, by its name. The name is the one key used
// everywhere (CLAUDE.md section 1): business_type.name, the route group folder (app/(restaurant)/), this folder's file
// (restaurant.ts), the type's install files (public/types/<type>/) and its address (<type>.fasolya.com).
// Adding a type adds one line here; nothing else in the app names a type.
import { restaurant } from "./restaurant.ts";

export const BUSINESS_TYPES = { restaurant } as const;
export type BusinessType = keyof typeof BUSINESS_TYPES;

const isType = (name: string): name is BusinessType => Object.hasOwn(BUSINESS_TYPES, name);

/** The type an address names: its first part, when that is a type (restaurant.fasolya.com, restaurant.localhost while
 *  developing). Null for an address that names none: business.fasolya.com (the login door), the shop's own
 *  <slug>.local.fasolya.com (its type is its business's). */
export function typeFromAddress(host: string): BusinessType | null {
  const first = host.toLowerCase().split(".")[0];
  return isType(first) ? first : null;
}
