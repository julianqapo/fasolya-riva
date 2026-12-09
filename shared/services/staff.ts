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
  /** Whether this staff member holds a permission now (the owner holds all), as fn_has_permission answers it: for a page to
   *  hide what the login cannot save. Only a help to the person: the database function still checks it. */
  holds(idStaff: number, code: string): Promise<boolean>;
  /** Every permission with its name, and the codes this staff member holds now (the owner: all), read once with a page so
   *  each button can fade and the page can say what this login cannot do (apps/staff/app/allowed.tsx; owner, 2026-12-09).
   *  Only a help to the person: the database function still checks every action. */
  allowed(idStaff: number): Promise<{ list: Permission[]; held: string[] }>;
}

// STAFF PASSWORD RULE's character classes, the same code points as fn_check_password (sql/rpc/fn_check_password.sql), so a
// password the screen ticks is one the database accepts: numbers 0-9 and the Arabic-Indic and Persian / Kurdish digits;
// signs the ASCII symbols and the Arabic ، ؛ ؟ ٪ ٫ ٬ ۔; a letter is any other character but a space or a control one.
const NUMBER = "0-9\u0660-\u0669\u06F0-\u06F9";
const SIGN = "!-\\/:-@\\[-`{-~\u060C\u061B\u061F\u066A-\u066C\u06D4";

/** Each part of the STAFF PASSWORD RULE, met or not, for the checklist under a password field (shared PasswordRules):
 *  8 characters or more, a letter in any language, a number, a sign, and not over 72 bytes (bcrypt ignores the rest). */
export function passwordChecks(p: string) {
  return {
    length: [...p].length >= 8,
    letter: new RegExp(`[^\\s\\p{Cc}${NUMBER}${SIGN}]`, "u").test(p),
    number: new RegExp(`[${NUMBER}]`, "u").test(p),
    sign: new RegExp(`[${SIGN}]`, "u").test(p),
    fits: new TextEncoder().encode(p).length <= 72,
  };
}
export type PasswordChecks = ReturnType<typeof passwordChecks>;

/** STAFF PASSWORD RULE, checked before sending so the person sees it at once (the database checks it again). */
export function passwordProblem(p: string): "WEAK_PASSWORD" | null {
  return Object.values(passwordChecks(p)).every(Boolean) ? null : "WEAK_PASSWORD";
}
