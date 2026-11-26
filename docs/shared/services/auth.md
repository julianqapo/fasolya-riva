# Login service (`shared/services/auth.ts`)

What it is for: who is using the staff app on this device.

- `current()` — the signed-in person and their business (`StaffSession`: business id, staff id, owner or not, the
  business's name, link name and type), or null. Built from the login's own claims (`id_business`, `id_staff`) and
  the rows the database lets that login read, never from what the app sends.
- `signInOwner(email, password)` — the owner's email login (Supabase Auth). Answers as codes: WRONG_LOGIN,
  EMAIL_NOT_VERIFIED, NOT_STAFF (an account with no business claims: it is signed out at once), LOGIN_BLOCKED,
  OFFLINE, TIMEOUT.
- `signOut()`, `onChange(listener)` — log out; hear sign-in, sign-out and a login taken away.
- Implementations: Supabase (`supabase/auth.ts`), and the pretend one (`mock/auth.ts`: starts signed in as Riva's
  owner; any email with any password except "wrong").
- Needs, in each Supabase project: the Custom Access Token hook switched on and pointing to
  `public.custom_access_token_hook` (Authentication > Hooks), or no owner login carries a business.
- Not yet: the staff username login (`signInStaff`), through the signing function (TOKEN SIGNING RULE).
