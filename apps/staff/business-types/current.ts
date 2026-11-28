// apps/staff/business-types/current.ts — the business type this staff app is showing: the one its address names
// (restaurant.fasolya.com → restaurant; CLAUDE.md section 1, Web addresses). The address is read once, when the app starts.
// shortcut: an address that names no type (business.fasolya.com, the shop's <slug>.local.fasolya.com) and the build itself
// (no address) use the first type listed; when a second type is built, those addresses take the signed-in business's type.
import { BUSINESS_TYPES, typeFromAddress, type BusinessType } from "./index.ts";

const first = Object.keys(BUSINESS_TYPES)[0] as BusinessType;
export const APP_TYPE: BusinessType = (typeof window !== "undefined" && typeFromAddress(window.location.hostname)) || first;
/** That type's own file: its menu, home page and installed app's name. */
export const TYPE = BUSINESS_TYPES[APP_TYPE];
