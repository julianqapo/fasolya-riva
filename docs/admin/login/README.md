# Login (`apps/admin/app/login/`)

**For:** Fasolya's team. **Who:** only emails in `admin_user`.

- **Send me a code** (`send-code`): sends a 6-digit code to the email (`sendEmailCode`, the same call as the owner's
  login). Any email gets its code, as on the staff app's Owner tab; whether it is an admin is decided only after, by
  `admin_sign_in`. Why: an admin is added by an admin in Settings, never by signing up here.
- **Log in** (`log-in`): checks the code (`verifyEmailCode`), then `admin_sign_in`. NO_PERMISSION: "This email is not an
  admin of Fasolya", logged out, back to the email.
- **Send the code again** (`resend`), **Use another email** (`change-email`).
- Theme and language under the card (`PreferencesBar`).

Logic `login.logic.ts` (`useLogin`); services `auth.sendCode`, `auth.verifyCode`. Desktop and tablet: the centred card;
phone: the same column with 12px sides (the theme row needs 336px on a 360px phone).
