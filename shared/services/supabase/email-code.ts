// shared/services/supabase/email-code.ts — sending and checking the 6-digit email code (Supabase Auth email OTP: EMAIL
// CODE LOGIN RULE), the same for owners (staff app) and customers (customer app), so both apps give the same error code
// for the same cause (CLEAR ERRORS). An email with no account gets one: signing up is the same step as logging in.
import { isAuthRetryableFetchError, type SupabaseClient, type Session } from "@supabase/supabase-js";
import { DbError, withTimeout } from "../errors.ts";
import { toDbError } from "./errors.ts";
import { deviceLogin } from "./device-login.ts";

/** `back`: the page the email's own button opens (it logs in on the device where the email is opened). */
export async function sendEmailCode(client: SupabaseClient, email: string, back: string | undefined): Promise<void> {
  const { error } = await withTimeout(client.auth.signInWithOtp({ email: email.trim().toLowerCase(),
    options: { shouldCreateUser: true, emailRedirectTo: back } }));
  if (!error) return;
  const msg = error.message.toLowerCase();
  // two different refusals: the project's email sender has used up its emails for the hour (Supabase's built-in one
  // allows only a few: pending-issues.md), or this email asked again within the minute
  if (error.code === "over_email_send_rate_limit" || msg.includes("email rate limit")) throw new DbError("EMAIL_LIMIT", error.message);
  if (error.status === 429 || msg.includes("security purposes") || msg.includes("rate limit")) throw new DbError("CODE_TOO_SOON", error.message);
  // the project refuses new accounts (sign-ups switched off in Supabase)
  if (error.code === "otp_disabled" || msg.includes("signups not allowed")) throw new DbError("SIGNUPS_CLOSED", error.message);
  if (msg.includes("invalid") && msg.includes("email")) throw new DbError("INVALID_VALUE", error.message);
  throw toDbError(error);
}

/** The email and code each app sent last and that were not refused: a code works once, so it is never checked twice. */
const sent = new WeakMap<SupabaseClient, string>();

/** Checks the code and logs this device in. The same code again, once this device holds the login it gave (accepted, then the
 *  account could not be read; or accepted after the app had given up waiting), gives that login back. Example: Omar types the
 *  right code in a lift, gets "no answer", taps Log in again, and was told his code is wrong although he was logged in. */
export async function verifyEmailCode(client: SupabaseClient, email: string, code: string): Promise<Session | null> {
  const address = email.trim().toLowerCase(), token = code.trim(), now = `${address} ${token}`;
  const before = sent.get(client);
  if (before === now) {
    const held = await deviceLogin(client);
    if (held?.user.email === address) return held;
  }
  sent.set(client, now);
  const { data, error } = await withTimeout(client.auth.verifyOtp({ email: address, token, type: "email" }));
  if (error) {
    if (!isAuthRetryableFetchError(error)) sent.set(client, before === now ? "" : before ?? "");   // refused: this code gave no login; an earlier one still did
    if (error.status === 429) throw new DbError("LOGIN_BLOCKED", error.message);
    if (/expired|invalid|token/i.test(error.message)) throw new DbError("WRONG_CODE", error.message);
    throw toDbError(error);
  }
  return data.session;
}
