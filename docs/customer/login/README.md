# Login (`apps/customer/app/login/`, go.fasolya.com/login)

**For:** signing up and logging in. Customers never have a password: Face ID or a fingerprint (a passkey, PASSKEY SIGN-UP
RULE), or their email and a code (EMAIL CODE LOGIN RULE).
**Who:** anyone; every business type.

Not drawn in the customer studio: it uses the staff app's login look (Fasolya's mark and name above one centred card,
the theme and language in a card under it), so both apps greet people the same way.

| Step | What happens |
|---|---|
| **Use Face ID or fingerprint** (highlighted, first; one button for both, owner 2026-12-12) | The phone offers the passkeys it keeps for go.fasolya.com; the one chosen opens its account (one still without its name goes to the name step). None on this phone (the phone's sheet closed: the browser cannot tell "none" from "closed", PASSKEY_CANCELLED), a new account: the `customer-signup` cloud function makes the login (at most 30 an hour from one network address, SIGNUP_LIMIT) and the name step comes. Shown only where the browser can use passkeys; elsewhere one line says to use the email (an app's built-in browser, an old phone). Why one button: two ("Use" and "Create") made people guess which one was theirs. |
| Email → **Send me a code** | A 6-digit code is emailed; an email with no account gets one (sign-up = log-in). |
| Code → **Log in** | The sixth digit sends it by itself. If it was accepted but the answer was lost, the same code again logs in (2026-12-04). Why: a code works once, so a weak signal turned the right code into "wrong code". **Send the code again** after a minute; **Use another email**. |
| Name (new account only) → **Start** | `register_customer` through the cloud API: the name, and an optional nickname (at most 30 characters) other customers see for chat and gifts. New with Face ID, the subtitle says "New here? Start saves your account with Face ID": Start first saves this phone's passkey (from the person's own tap, which Safari asks of every Face ID request), then the name. Under Start, **Have an account? Use your email** signs this empty login out and goes back to the email, so a person whose account is on another phone never makes a second one (the login left behind has no passkey and no account, and the function removes it after 24 hours). A Face ID account that already has its passkey sees "Signed in with Face ID" and a line to add an email later on Account; it has no "Use another email", since signing out there would only leave a passkey with no account. On a short screen (under 700px high) the nickname's line steps aside. |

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
