# Login (`apps/customer/app/login/`, go.fasolya.com/login)

**For:** signing up and logging in. Customers never have a password (EMAIL CODE LOGIN RULE).
**Who:** anyone; every business type.

Not drawn in the customer studio: it uses the staff app's login look (Fasolya's mark and name above one centred card,
the theme and language in a card under it), so both apps greet people the same way.

| Step | What happens |
|---|---|
| Email → **Send me a code** | A 6-digit code is emailed; an email with no account gets one (sign-up = log-in). |
| Code → **Log in** | The sixth digit sends it by itself. If it was accepted but the answer was lost, the same code again logs in (2026-12-04). Why: a code works once, so a weak signal turned the right code into "wrong code". **Send the code again** after a minute; **Use another email**. |
| Name (new email only) → **Start** | `register_customer` through the cloud API: the name, and an optional nickname (at most 30 characters) other customers see for chat and gifts. |

Then back to the page that sent the person here (`?next=`, only a page of this app, `login.next.ts`), or Places. The
address is read the way the browser reads it, not by its first letters (2026-12-03). Why: the browser drops a tab inside an
address, so a link with `?next=/<tab>/evil.example` passed the check and sent a person who had just logged in to a copy of
the login page on another site.
Logic: `useLogin()` (`login.logic.ts`) → `auth` (`shared/services/customer.ts`). Errors: CODE_TOO_SOON, EMAIL_LIMIT,
SIGNUPS_CLOSED, INVALID_VALUE, WRONG_CODE, LOGIN_BLOCKED, NAME_REQUIRED, NICKNAME_LONG, NO_PERMISSION, OFFLINE, TIMEOUT —
each its own message (CLEAR ERRORS).
