# Login service (`shared/services/auth.ts`)

What it is for: who is using the staff app on this device.

- `current()` — the signed-in person and their business (`StaffSession`: business id, staff id, owner or not, the
  business's name, link name and type), or null. Built from the login's own claims (`id_business`, `id_staff`) and
  the rows the database lets that login read, never from what the app sends.
- `sendOwnerCode(email)` — emails a 6-digit code (Supabase email OTP, never a password: EMAIL CODE LOGIN RULE); never
  makes an account. Answers: NOT_STAFF (no account), CODE_TOO_SOON, INVALID_VALUE, OFFLINE, TIMEOUT.
- `verifyOwnerCode(email, code)` — checks it and signs in. Answers: WRONG_CODE, NOT_STAFF (an account with no business
  claims: it is signed out at once), LOGIN_BLOCKED, OFFLINE, TIMEOUT.
- `signOut()`, `onChange(listener)` — log out; hear sign-in, sign-out and a login taken away.
- Implementations: Supabase (`supabase/auth.ts`), and the pretend one (`mock/auth.ts`: starts signed in as Riva's
  owner; any email gets a code, and the code is 123456).
- Needs, in each Supabase project: the Custom Access Token hook switched on and pointing to
  `public.custom_access_token_hook` (Authentication > Hooks), or no owner login carries a business.
- Needs too: the code in the Magic Link and Confirm signup templates (`cloud/email-templates/`), and Email OTP
  expiration 600 seconds.
- Not yet: the staff username login (`signInStaff`), through the signing function (TOKEN SIGNING RULE).
