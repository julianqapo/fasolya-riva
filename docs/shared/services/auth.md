# Login service (`shared/services/auth.ts`)

What it is for: who is using the staff app on this device.

- `current()` — the signed-in person and their business (`StaffSession`: business id, staff id, owner or not, their
  look (`colorMode`: staff.color_mode) and language (`language`: staff.language, null when never chosen), the business's name, link name, type, mode and time zone), or null. The session sets the time zone for every screen
  (`zone.ts`: `setBusinessZone`) before any page sees it. Built from the login's own claims (`id_business`, `id_staff`) and
  the rows the database lets that login read, never from what the app sends. When that cannot be read it fails (OFFLINE,
  TIMEOUT, UNKNOWN; from a shop PC also DATABASE_AWAY, DATABASE_BUSY, CLOUD_UNREACHABLE, EMERGENCY_CLOSED), never "nobody"; a login the server refuses is
  LOGIN_AGAIN. Both apps read it through `checkSignIn` (`shared/services/sign-in.ts`), which tells the two apart: only a refusal
  is signed out. Example: one failed read on a weak Wi-Fi asked a waiter for their password again.
- `sendOwnerCode(email, language)` — emails a 6-digit code (Supabase email OTP, never a password: EMAIL CODE LOGIN RULE); an email
  with no account gets one (owners sign up this way), keeping `language` (the screen's) so its first code email comes in it.
  The owner's language on their staff row is copied onto their email login on every sign-in and every `saveLanguage`
  (`keepEmailLanguage`, `email-code.ts`), where the code emails read it (cloud/email-templates/README.md). Under the POS
  username and password there is no email login to copy to: the next email sign-in copies it (owner, 2026-12-13). Answers: CODE_TOO_SOON, EMAIL_LIMIT, SIGNUPS_CLOSED, INVALID_VALUE,
  OFFLINE, TIMEOUT.
- `verifyOwnerCode(email, code)` — checks it and signs in: the session, or null when the email has no business yet.
  Answers: WRONG_CODE, LOGIN_BLOCKED, OFFLINE, TIMEOUT. The right code whose answer (or the account read after it) was lost:
  the same email and code again, on the same open page, gives the login this device already holds (`supabase/email-code.ts`, shared
  with the customer app, 2026-12-04). Why: a code works once; Riva's second tap said "wrong code" for the right one. Any other
  code, and the used one after Log out, is refused.
- `pendingOwner()` — signed in by email but with no business: that email (the page goes straight to creating it).
- `registerBusiness({ name, slug, timezone, currency })` — `register_business`, then a fresh login that now carries the
  business. Answers: SLUG_TAKEN, EMAIL_TAKEN, INVALID_VALUE, EMAIL_NOT_VERIFIED (also a customer's Face ID account with no email
  of its own yet, 0393), NO_PERMISSION, LOGIN_UNAVAILABLE.
- `signInStaff(slug, username, password)` — staff and the owner's POS login, through the signing function
  (`cloud/functions/staff-login`). On a shop PC's own address the login page passes an empty `slug`: the PC uses its own
  (owner, 2026-12-05; docs/staff/login/README.md). It also sends `device`, the random name this browser made for itself once
  and keeps (`device-name.ts`, tested; made with `crypto.getRandomValues`, so also on the plain emergency page): a shop PC knows
  the tablet by it at any address and does not slow it while its username is guessed (LOGIN TRY LIMIT RULE point 7, 0400); the
  cloud takes no notice of it, and a browser that keeps nothing sends none. Why: the router changes addresses. Example: after
  a power cut every tablet had a new one, and Omar, whose username was being guessed, could log in nowhere. Its 12-hour login is kept on the device (`supabase/staff-token.ts`, tested) and
  sent with every read and write; when it ends the device is signed out by itself. The 12 hours are counted on the device's own
  clock from the moment it logs in, never on the shop PC's (LOCAL CLOCK RULE). Why: a PC that woke up in 2020 gave logins that had
  "ended" 6 years ago, and no tablet could log in. Answers: WRONG_LOGIN,
  LOGIN_BLOCKED (with the time it may try again), LOGIN_SLOWED (a shop PC only, LOGIN TRY LIMIT RULE point 7), BUSINESS_CLOSED, STAFF_INACTIVE, LOGIN_UNAVAILABLE, OFFLINE,
  TIMEOUT. One login per device: an owner login replaces a staff one and the other way round (on this device only).
- `saveColorMode(mode)` — saves the person's look, light, dark or system, on their own staff row (`set_my_theme`). The
  staff app calls it on every change of look (`AccountChoices` in `apps/staff/app/session.tsx`), and on signing in the
  saved look becomes the device's, so on a shared tablet each person gets their own. Why: staff share tablets; Sara's
  Dark must not stay on the tablet for Omar. A failed save (offline, or the cloud address of a business working on its
  shop PC, which is view only) keeps the look on the device and tries again with the next change.
- `saveLanguage(language)` — saves the person's app language on their own staff row (`set_my_language`, 0198), the same way:
  on every change, and applied when they sign in. A language never chosen leaves the device's as it is. Example: Ahmad
  leaves the bar tablet in Arabic; Hevi signs in and it switches to her Kurdish.
- `signOut()` — ends the login on this device only, also with no internet; never fails.
- `onChange(listener)` — hear sign-in, sign-out and a login taken away. A login renewed in the background whose read then fails
  changes nothing.
- The email login kept on the device is read and ended only through `supabase/device-login.ts` (`deviceLogin`, `leaveDevice`),
  the same for owners and customers (guard: `sign-in.test.ts`). Why: the library says "no session" for a login it could not
  renew, and its plain log out ends every device, and none when there is no internet.
- Implementation: Supabase (`supabase/auth.ts`: two clients, one for the owner's Supabase Auth and one for data,
  which sends whichever login the device holds). Tested on real rows in `supabase/auth.int.test.ts`, on the development
  copy of the cloud database (NO DUMMY DATA RULE): a new owner signs up with an email code on the restaurant address,
  creates the business, sets and uses a POS login, opens the app and logs out with the internet cut, and closes the business; Riva's waiter logs in and saves their look and language. Its one stand-in is the
  browser's storage, where the app keeps the login.
- Needs, in each Supabase project: the Custom Access Token hook switched on and pointing to
  `public.custom_access_token_hook` (Authentication > Hooks), or no owner login carries a business.
- Needs too: the code in the Magic Link and Confirm signup templates (`cloud/email-templates/`), and Email OTP
  expiration 600 seconds.
