// apps/customer/app/session.check.ts — reading who is signed in on this device (session.tsx), where "could not be checked" is
// never "signed out". Its own file so it can be tested without the browser. Example: Lana opens the app in a lift; she is
// signed in, but the one read failed and the app asked for her email and a code.
import { errorCode } from "../../../shared/services/errors.ts";
import type { CustomerSession } from "../../../shared/services/customer.ts";

/** Answers that say nothing about the person: no internet, no answer in time, a server that failed. Any other refusal
 *  (a login that is not a customer's) means nobody is signed in here. */
const NOT_KNOWN = ["OFFLINE", "TIMEOUT", "UNKNOWN"];

/** failed: the message to show with Try again while it is not known whether someone is signed in. */
export type SignIn = { session: CustomerSession | null; failed: string | null };

export async function checkSignIn(current: () => Promise<CustomerSession | null>): Promise<SignIn> {
  try { return { session: await current(), failed: null }; }
  catch (e) { const code = errorCode(e); return { session: null, failed: NOT_KNOWN.includes(code) ? `error.${code}` : null }; }
}
