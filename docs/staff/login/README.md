# Login (`apps/staff/app/login/`)

What it is for: signing in to the staff app on a device. Outside the business-type groups: every type logs in the
same way.

- Who: the owner, with the email and password they signed up with (Supabase Auth; the database adds their business
  and staff row to the login, `custom_access_token_hook`). Staff log in with a username when the signing function is
  built (TOKEN SIGNING RULE; staff never get Supabase accounts).
- Every signed-in page sits in `(shared)/layout.tsx`, the guard: until the login is known it shows "Loading…", so no
  page flashes; a device that is not signed in goes to `/login/?next=<the page>` and comes back after; an account of
  another business type is told its own address.
- After logging in: back to the page in `?next=`, only when it is a page of this app (`login.next.ts`, tested: a link
  with `?next=https://evil.example` goes home instead), else the type's home page (`business-types/restaurant.ts`).
- Already signed in: the page goes straight on.
- Log out: at the bottom of the menu on every signed-in page (`staff-shell.tsx`), with its help.
- A login the database stops accepting (LOGIN_AGAIN: expired or password changed, STAFF TOKEN RULE; STAFF_INACTIVE)
  signs the device out, and the guard sends it here.

## Buttons
- Log in (also Enter) — one request at a time, spinner while it runs; the typed email and password stay on failure.
- The eye — shows or hides the password.
- The "?" — the page's help.

## Every answer
WRONG_LOGIN (the same for a wrong email or password), EMAIL_NOT_VERIFIED, NOT_STAFF (a customer's account or an
email with no business: it is signed out at once), LOGIN_BLOCKED (too many tries), OFFLINE, TIMEOUT, FIELDS_REQUIRED
(nothing typed: checked before sending), anything else UNKNOWN.

## Layouts
- Desktop: Fasolya and what the app is for on one side, the login card on the other.
- Tablet: Fasolya above one centred card.
- Phone: the whole screen is the form, Log in at the bottom under the thumb.

## Files
`page.tsx`, `login.logic.ts` (`useLogin`), `login.next.ts` and `login.test.ts`, `login.view.desktop.tsx` /
`.tablet.tsx` / `.phone.tsx`, `login.view.shared.ts`, `login.sections.tsx` (brand, header, form), `login.module.css`,
`login.help.ts`, `i18n/`.

## Services
`useServices().auth.signInOwner` (`shared/services/auth.ts`); the session from `app/session.tsx`.
