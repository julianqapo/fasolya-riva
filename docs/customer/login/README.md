# Login (`apps/customer/app/login/`, go.fasolya.com/login)

**For:** signing up and logging in. Customers never have a password: Face ID or a fingerprint (a passkey, PASSKEY SIGN-UP
RULE), or their email and a code (EMAIL CODE LOGIN RULE).
**Who:** anyone; every business type.

Not drawn in the customer studio: it uses the staff app's login look (Fasolya's mark and name above one centred card,
the theme and language in a card under it), so both apps greet people the same way.

| Step | What happens |
|---|---|
| **Use Face ID or fingerprint** (highlighted, first) | The phone offers the passkeys it keeps for go.fasolya.com; the one chosen opens its account. An account still without its name goes to the name step. Shown only where the browser can use passkeys; elsewhere one line says to use the email (an app's built-in browser, an old phone). |
| **New here? Create an account with Face ID** | No email: the `customer-signup` cloud function makes the account (at most 30 an hour from one network address, SIGNUP_LIMIT), this phone saves its passkey, then the name step. If the phone's Face ID is closed or fails, the login on this phone ends and nothing is kept (a login with no passkey and no name is removed by the function after 24 hours). |
| Email → **Send me a code** | A 6-digit code is emailed; an email with no account gets one (sign-up = log-in). |
| Code → **Log in** | The sixth digit sends it by itself. If it was accepted but the answer was lost, the same code again logs in (2026-12-04). Why: a code works once, so a weak signal turned the right code into "wrong code". **Send the code again** after a minute; **Use another email**. |
| Name (new account only) → **Start** | `register_customer` through the cloud API: the name, and an optional nickname (at most 30 characters) other customers see for chat and gifts. A Face ID account sees "Signed in with Face ID" and a line to add an email later on Account, so another phone can sign in too; it has no "Use another email", since signing out there would only leave a passkey with no account. |

Then back to the page that sent the person here (`?next=`, only a page of this app, `login.next.ts`), or Places. The
address is read the way the browser reads it, not by its first letters (2026-12-03). Why: the browser drops a tab inside an
address, so a link with `?next=/<tab>/evil.example` passed the check and sent a person who had just logged in to a copy of
the login page on another site.
Logic: `useLogin()` (`login.logic.ts`) → `auth` (`shared/services/customer.ts`, `supabase/passkey.ts`). Errors: CODE_TOO_SOON,
EMAIL_LIMIT, SIGNUPS_CLOSED, INVALID_VALUE, WRONG_CODE, LOGIN_BLOCKED, NAME_REQUIRED, NICKNAME_LONG, NO_PERMISSION, OFFLINE,
TIMEOUT, and for Face ID PASSKEY_CANCELLED, PASSKEY_NOT_FOUND, PASSKEY_EXPIRED, PASSKEY_UNSUPPORTED, PASSKEY_UNAVAILABLE,
PASSKEY_FAILED, SIGNUP_LIMIT, SIGNUP_UNAVAILABLE — each its own message (CLEAR ERRORS), and every Face ID one points to the
email. Why: a phone whose Face ID fails must still have a way in. Example: Face ID sign-in is switched off on the project;
the page says "Face ID sign-in is off right now. Use your email." (PASSKEY_UNAVAILABLE).
