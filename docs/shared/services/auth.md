# Login service (`shared/services/auth.ts`)

What it is for: who is using the staff app on this device.

- `current()` — the signed-in person and their business (`StaffSession`: business id, staff id, owner or not, their
  look (`colorMode`: staff.color_mode) and language (`language`: staff.language, null when never chosen), the business's name, link name, type, mode and time zone), or null. The session sets the time zone for every screen
  (`zone.ts`: `setBusinessZone`) before any page sees it. Built from the login's own claims (`id_business`, `id_staff`) and
  the rows the database lets that login read, never from what the app sends.
- `sendOwnerCode(email)` — emails a 6-digit code (Supabase email OTP, never a password: EMAIL CODE LOGIN RULE); an email
  with no account gets one (owners sign up this way). Answers: CODE_TOO_SOON, EMAIL_LIMIT, SIGNUPS_CLOSED, INVALID_VALUE,
  OFFLINE, TIMEOUT.
- `verifyOwnerCode(email, code)` — checks it and signs in: the session, or null when the email has no business yet.
  Answers: WRONG_CODE, LOGIN_BLOCKED, OFFLINE, TIMEOUT.
- `pendingOwner()` — signed in by email but with no business: that email (the page goes straight to creating it).
- `registerBusiness({ name, slug, timezone, currency })` — `register_business`, then a fresh login that now carries the
  business. Answers: SLUG_TAKEN, EMAIL_TAKEN, INVALID_VALUE, EMAIL_NOT_VERIFIED, NO_PERMISSION, LOGIN_UNAVAILABLE.
- `signInStaff(slug, username, password)` — staff and the owner's POS login, through the signing function
  (`cloud/functions/staff-login`). Its 12-hour login is kept on the device (`supabase/staff-token.ts`, tested) and
  sent with every read and write; when it ends the device is signed out by itself. Answers: WRONG_LOGIN,
  LOGIN_BLOCKED (with the time it may try again), BUSINESS_CLOSED, STAFF_INACTIVE, LOGIN_UNAVAILABLE, OFFLINE,
  TIMEOUT. One login per device: an owner login replaces a staff one and the other way round.
- `saveColorMode(mode)` — saves the person's look, light, dark or system, on their own staff row (`set_my_theme`). The
  staff app calls it on every change of look (`AccountChoices` in `apps/staff/app/session.tsx`), and on signing in the
  saved look becomes the device's, so on a shared tablet each person gets their own. Why: staff share tablets; Sara's
  Dark must not stay on the tablet for Omar. A failed save (offline, or the cloud address of a business working on its
  shop PC, which is view only) keeps the look on the device and tries again with the next change.
- `saveLanguage(language)` — saves the person's app language on their own staff row (`set_my_language`, 0198), the same way:
  on every change, and applied when they sign in. A language never chosen leaves the device's as it is. Example: Ahmad
  leaves the bar tablet in Arabic; Hevi signs in and it switches to her Kurdish.
- `signOut()`, `onChange(listener)` — log out; hear sign-in, sign-out and a login taken away.
- Implementation: Supabase (`supabase/auth.ts`: two clients, one for the owner's Supabase Auth and one for data,
  which sends whichever login the device holds). Tested on real rows in `supabase/auth.int.test.ts`, on the development
  copy of the cloud database (NO DUMMY DATA RULE): a new owner signs up with an email code on the restaurant address,
  creates the business, sets and uses a POS login, and closes the business; Riva's waiter logs in and saves their look and language. Its one stand-in is the
  browser's storage, where the app keeps the login.
- Needs, in each Supabase project: the Custom Access Token hook switched on and pointing to
  `public.custom_access_token_hook` (Authentication > Hooks), or no owner login carries a business.
- Needs too: the code in the Magic Link and Confirm signup templates (`cloud/email-templates/`), and Email OTP
  expiration 600 seconds.
