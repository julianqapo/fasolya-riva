// shared/services/auth.ts — who is using the staff app: logging in, logging out, and the login being taken away (it
// expired, the password changed: STAFF TOKEN RULE). The page knows only this interface; services.container.ts picks
// Supabase or the pretend one. Owners log in with their email and a 6-digit code sent to it, never a password (owner,
// 2026-11-26; Supabase Auth email OTP; the database adds their business, custom_access_token_hook). Staff log in with a username through the signing function (TOKEN SIGNING RULE), added
// with that function.

/** The signed-in person and their business, read from the login and the database, never from what the app sends. */
export type StaffSession = {
  idBusiness: number;
  idStaff: number;
  isOwner: boolean;
  business: { name: string; slug: string; type: string };
};

export interface AuthService {
  /** The person signed in on this device, or null. */
  current(): Promise<StaffSession | null>;
  /** Sends a 6-digit code to the owner's email. Only an existing account gets one (no account is made here). Errors:
   *  NOT_STAFF (no account with that email), CODE_TOO_SOON (asked again within a minute), INVALID_VALUE (not an email),
   *  OFFLINE, TIMEOUT. */
  sendOwnerCode(email: string): Promise<void>;
  /** Checks the code and signs in. Errors: WRONG_CODE (wrong or expired), NOT_STAFF (an account with no business),
   *  LOGIN_BLOCKED (too many tries), OFFLINE, TIMEOUT. */
  verifyOwnerCode(email: string, code: string): Promise<StaffSession>;
  signOut(): Promise<void>;
  /** Called when the person signs in or out on this device, or their login is taken away. Returns the way to stop. */
  onChange(listener: (session: StaffSession | null) => void): () => void;
}
