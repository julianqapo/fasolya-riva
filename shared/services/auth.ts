// shared/services/auth.ts — who is using the staff app: logging in, logging out, and the login being taken away (it
// expired, the password changed: STAFF TOKEN RULE). The page knows only this interface; services.container.ts gives
// it the Supabase one. Owners log in with their email and a 6-digit code sent to it, never a password (owner,
// 2026-11-26; Supabase Auth email OTP; the database adds their business, custom_access_token_hook). Staff (and the
// owner's POS login) log in with the business's link name, a username and a password through the signing function
// (cloud/functions/staff-login, TOKEN SIGNING RULE).

/** The signed-in person and their business, read from the login and the database, never from what the app sends. */
export type StaffSession = {
  idBusiness: number;
  idStaff: number;
  isOwner: boolean;
  username: string | null;   // the staff login's name, shown on the user card; the owner logs in by email and has none
  /** The look this person chose (staff.color_mode): light, dark, or "system" = Automatic, following the device. It is
   *  saved on their own row, so on a shared tablet each person gets their own look, and it follows them to any device. */
  colorMode: "light" | "dark" | "system";
  /** The app language this person chose (staff.language, 0198), or null when never chosen: the device keeps its own. Saved
   *  on their own row like the look, so on a shared tablet each person gets their own language. */
  language: "en" | "ar" | "syr" | "ku" | null;
  /** `syncType`: 'hybrid' when the shop's computer is the source of truth: on the cloud address the app is then view only
   *  (CLAUDE.md section 2, Hybrid view-only mode). */
  business: { name: string; slug: string; type: string; syncType: "cloud" | "hybrid";
    /** Its own time zone (business.timezone): every time on screen and every "today" is counted in it (zone.ts). */
    timeZone: string };
};

/** What the owner types to create their business. */
export type NewBusiness = { name: string; slug: string; timezone: string; currency: { code: string; symbol: string } };

export interface AuthService {
  /** The person signed in on this device, or null. When that cannot be read it fails, it never says null: OFFLINE, TIMEOUT,
   *  UNKNOWN, on a shop PC also DATABASE_AWAY, DATABASE_BUSY and CLOUD_UNREACHABLE (sign-in.ts). A login the server refuses: LOGIN_AGAIN. */
  current(): Promise<StaffSession | null>;
  /** Sends a 6-digit code to the owner's email; an email with no account gets one made (this is how owners sign up:
   *  EMAIL CODE LOGIN RULE). Errors: CODE_TOO_SOON (asked again within a minute), EMAIL_LIMIT (the email sender has
   *  sent all it may this hour), SIGNUPS_CLOSED (the project takes no new accounts), INVALID_VALUE (not an email),
   *  OFFLINE, TIMEOUT. `language`: the screen's, so a new owner's first code email comes in it (cloud/email-templates/README.md). */
  sendOwnerCode(email: string, language: NonNullable<StaffSession["language"]>): Promise<void>;
  /** Checks the code and signs in. The session, or null when this email has no business yet (a new owner, or a
   *  customer's account): the page then asks for the business (registerBusiness). Errors: WRONG_CODE (wrong or
   *  expired), LOGIN_BLOCKED (too many tries), OFFLINE, TIMEOUT. */
  verifyOwnerCode(email: string, code: string): Promise<StaffSession | null>;
  /** Signed in by email but with no business yet: that email, so the page can go straight to creating the business. */
  pendingOwner(): Promise<{ email: string } | null>;
  /** Creates the business of the signed-in email (register_business: the type from the address, the email from the
   *  login, the base currency chosen; BUSINESS REGISTRATION RULE) and opens it. Errors: SLUG_TAKEN, EMAIL_TAKEN,
   *  INVALID_VALUE, EMAIL_NOT_VERIFIED, NO_PERMISSION, LOGIN_UNAVAILABLE, OFFLINE, TIMEOUT. */
  registerBusiness(input: NewBusiness): Promise<StaffSession>;
  /** Staff and the owner's POS login: link name, username, password, checked by the signing function. Errors:
   *  WRONG_LOGIN (the same for a wrong link name, username or password), LOGIN_BLOCKED (too many wrong tries from this
   *  device; retryAt on the error), LOGIN_SLOWED (a shop PC only: somebody guesses this username, and this person has not
   *  logged in on this device in the last 7 days; retryAt too; the device is known by the name device-name.ts keeps), BUSINESS_CLOSED, STAFF_INACTIVE, LOGIN_UNAVAILABLE, OFFLINE, TIMEOUT. */
  signInStaff(slug: string, username: string, password: string): Promise<StaffSession>;
  /** Ends the login on this device only, also with no internet. Never fails. */
  signOut(): Promise<void>;
  /** Saves the signed-in person's look on their own staff row (set_my_theme). Errors: INVALID_VALUE, STAFF_INACTIVE,
   *  LOGIN_AGAIN, OFFLINE, TIMEOUT; on the cloud address of a business working on its shop PC the cloud copy refuses
   *  every change (Hybrid view-only mode), and the look stays on this device only. */
  saveColorMode(mode: StaffSession["colorMode"]): Promise<void>;
  /** Saves the signed-in person's app language on their own staff row (set_my_language). Errors: INVALID_VALUE,
   *  STAFF_INACTIVE, LOGIN_AGAIN, OFFLINE, TIMEOUT; refused like saveColorMode on a view-only address. */
  saveLanguage(language: NonNullable<StaffSession["language"]>): Promise<void>;
  /** Called when the person signs in or out on this device, or their login is taken away. Returns the way to stop. */
  onChange(listener: (session: StaffSession | null) => void): () => void;
}
