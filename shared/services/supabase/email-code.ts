// shared/services/supabase/email-code.ts — sending and checking the 6-digit email code (Supabase Auth email OTP: EMAIL
// CODE LOGIN RULE), the same for owners (staff app) and customers (customer app), so both apps give the same error code
// for the same cause (CLEAR ERRORS). An email with no account gets one: signing up is the same step as logging in.
import { isAuthRetryableFetchError, type SupabaseClient, type Session } from "@supabase/supabase-js";
import { DbError, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";
import { deviceLogin } from "./device-login.ts";

/** The app's four languages: the one a code email is written in (cloud/email-templates/README.md). */
export type EmailLanguage = "en" | "ar" | "syr" | "ku";

/** `back`: the page the email's own button opens (it logs in on the device where the email is opened). `language`: the one
 *  the screen shows. Supabase keeps it on the login only when this email makes a new one (a first sign-up), so the very first
 *  code email already comes in it; an existing login keeps the language saved on it (keepEmailLanguage). */
export async function sendEmailCode(client: SupabaseClient, email: string, back: string | undefined, language: EmailLanguage): Promise<void> {
  const { error } = await withTimeout(client.auth.signInWithOtp({ email: email.trim().toLowerCase(),
    options: { shouldCreateUser: true, emailRedirectTo: back, data: { language } } }));
  if (!error) return;
  const msg = error.message.toLowerCase();
  // two different refusals: the project's email sender has used up its emails for the hour (Supabase's built-in one
  // allows only a few: pending-issues.md), or this email asked again within the minute
  if (error.code === "over_email_send_rate_limit" || msg.includes("email rate limit")) throw new DbError("EMAIL_LIMIT", error.message);
  if (error.status === 429 || msg.includes("security purposes") || msg.includes("rate limit")) throw new DbError("CODE_TOO_SOON", error.message);
  // the project refuses new accounts (sign-ups switched off in Supabase)
  if (error.code === "otp_disabled" || msg.includes("signups not allowed")) throw new DbError("SIGNUPS_CLOSED", error.message);
  if (error.code === "email_address_invalid" || (msg.includes("invalid") && msg.includes("email"))) throw new DbError("EMAIL_INVALID", error.message);
  throw toDbError(error);
}

/** Keeps the person's chosen language on their Supabase login (user_metadata.language), the only place the code emails can
 *  read it ({{ .Data }}): called when they pick a language and on every sign-in with their saved one (owner, 2026-12-13).
 *  Why the app and not the database: Supabase lets no database function write its logins. Nothing is sent when the login
 *  already says it. A failure is left: the language itself is saved on their row, and the next sign-in copies it again.
 *  Example: Lana picks Kurdish on her phone; her next login code, read on her PC, comes in Kurdish. */
export async function keepEmailLanguage(client: SupabaseClient, session: Session | null, language: EmailLanguage | null | undefined): Promise<void> {
  if (!session || !language || session.user.user_metadata?.language === language) return;
  await withTimeout(client.auth.updateUser({ data: { language } })).catch(() => undefined);
}

/** The email and code each app sent last and that were not refused: a code works once, so it is never checked twice. */
const sent = new WeakMap<SupabaseClient, string>();

/** Checks the code and logs this device in. The same code again, once this device holds the login it gave (accepted, then the
 *  account could not be read; or accepted after the app had given up waiting), gives that login back. Example: Omar types the
 *  right code in a lift, gets "no answer", taps Log in again, and was told his code is wrong although he was logged in.
 *  `recheck`: the device was signed in as this email before the code was asked (the admin's "Confirm it's you"), so the login
 *  it holds proves nothing and the code is always checked. Why: the held login is the old one, with its old code time.
 *  Example: an admin's Confirm gets no answer; Confirm again closed the window on the old login, and the change was then
 *  refused for a code older than 10 minutes. Now the code is checked again: used up by the lost try, the window says so and
 *  the admin sends a new one. */
export async function verifyEmailCode(client: SupabaseClient, email: string, code: string, recheck = false): Promise<Session | null> {
  const address = email.trim().toLowerCase(), token = code.trim(), now = `${address} ${token}`;
  const before = sent.get(client);
  if (before === now && !recheck) {
    const held = await deviceLogin(client);
    if (held?.user.email === address) return held;
  }
  sent.set(client, now);
  const { data, error } = await withTimeout(client.auth.verifyOtp({ email: address, token, type: "email" }));
  if (error) {
    if (isAuthRetryableFetchError(error)) throw toDbError(error);
    sent.set(client, before === now ? "" : before ?? "");   // refused: this code gave no login; an earlier one still did
    if (error.status === 429) throw new DbError("LOGIN_BLOCKED", error.message);
    if (error.code === "otp_expired" || /\b(otp|token)\b.*(expired|invalid)|(expired|invalid).*\b(otp|token)\b/i.test(error.message))
      throw new DbError("WRONG_CODE", error.message);
    throw toDbError(error);
  }
  return data.session;
}
