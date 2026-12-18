// shared/services/sign-in.ts — reading who is signed in on this device, where "could not be checked" is never "signed out".
// Used by both apps' session.tsx and the staff login service. Example: Lana opens the app in a lift; she is signed in, but
// the one read failed and the app asked for her email and a code.
import { errorCode, NO_ANSWER } from "./errors.ts";

/** No answer (NO_ANSWER) says nothing about the person. Any other refusal (a login the database no longer accepts) means
 *  nobody is signed in here. */
const NOT_KNOWN = NO_ANSWER;

/** failed: the message to show with Try again while it is not known whether someone is signed in. */
export type SignIn<Session> = { session: Session | null; failed: string | null };

export async function checkSignIn<Session>(current: () => Promise<Session | null>): Promise<SignIn<Session>> {
  try { return { session: await current(), failed: null }; }
  catch (e) { const code = errorCode(e); return { session: null, failed: NOT_KNOWN.includes(code) ? `error.${code}` : null }; }
}
