// shared/services/staff.ts — what the Staff page needs from the database: the business's staff (staff), the list of
// permissions (access_list) and who holds which (access_permission), and the functions that change them (add_staff,
// update_staff, set_staff_permission). Staff log in with a username and password checked by the server (LOCAL LOGIN
// RULE): the password goes to the database function once and is stored only as a hash. The page knows only this interface.
import type { LocalText } from "./text.ts";

export type StaffMember = { id: number; username: string; isOwner: boolean; isActive: boolean; permissions: number[] };
/** A permission (access_list): its code and its name in the four languages. */
export type Permission = { id: number; code: string; name: LocalText };
export type StaffData = { staff: StaffMember[]; permissions: Permission[] };

export interface StaffDb {
  load(): Promise<StaffData>;
  /** Owner only. Errors: INVALID_VALUE, WEAK_PASSWORD (STAFF PASSWORD RULE), USERNAME_TAKEN, NO_PERMISSION. */
  add(username: string, password: string): Promise<number>;
  /** A null password keeps it. Errors: ADMIN_LOCKED (the owner is never suspended or removed), WEAK_PASSWORD, USERNAME_TAKEN. */
  update(s: StaffMember, next: { username: string; password: string | null; isActive: boolean; removed: boolean }): Promise<void>;
  /** Errors: ADMIN_LOCKED (the owner holds all), PERMISSION_NOT_HELD (only what the caller holds), NOT_FOUND. */
  setPermission(idStaff: number, idPermission: number, on: boolean): Promise<void>;
}

/** STAFF PASSWORD RULE, checked before sending so the person sees it at once (the database checks it again):
 *  8 characters or more, a letter in any language, a number and a special character. */
export function passwordProblem(p: string): "WEAK_PASSWORD" | null {
  return p.length >= 8 && /\p{L}/u.test(p) && /\p{N}/u.test(p) && /[^\p{L}\p{N}\s]/u.test(p) && new TextEncoder().encode(p).length <= 72 ? null : "WEAK_PASSWORD";
}
