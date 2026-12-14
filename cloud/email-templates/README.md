# Email templates (`cloud/email-templates/`)

The emails Supabase Auth sends, in Fasolya's look (sql/RULES.md: EMAIL CODE LOGIN RULE). They live here so every
Supabase project (development, production) gets exactly the same email; a change is made here first, then pasted.

| File | Supabase template (Authentication > Emails > Templates) | Subject |
|---|---|---|
| `login-code.html` | Magic Link | `رمز الدخول {{ .Token }} · Your Fasolya login code` |
| `signup-code.html` | Confirm signup | `رمز التسجيل {{ .Token }} · Your Fasolya sign-up code` |
| `email-change-code.html` | Change Email Address | `رمز التأكيد {{ .Token }} · Confirm your email for Fasolya` |

A new owner's first code comes in the Confirm signup email (their account is made with it); every later code in the
Magic Link email. Each shows the 6-digit code (`{{ .Token }}`), to type on any device (the email opened on a phone, the login on the PC),
and a button (`{{ .ConfirmationURL }}`) that logs in on the device where the email is opened. The button returns to
the login page it was asked from, so every address the app runs on must be allowed in Authentication > URL
Configuration > Redirect URLs: `https://*.fasolya.com/**` on production, `http://*.localhost:3100/**` on development.

The Change Email Address email has the code only: a customer who made their account with Face ID adds an email on Account
and types the code there (sql/RULES.md: PASSKEY SIGN-UP RULE point 6).

Settings to set in every project (Authentication > Providers > Email): Email OTP expiration 600 seconds (10 minutes),
Email OTP length 6, and "Secure email change" off. Why the last: on, Supabase also sends a code to the old address, and a
Face ID account's old address is a stand-in no inbox receives, so its email could never be added. Why: the app's code box takes exactly 6 digits; the development project
was on 8, so every typed code failed. On the development project: the login and sign-up templates pasted 2026-11-26; the
Change Email Address template pasted and "Secure email change" turned off 2026-12-13. Why: until then Supabase sent its own
email with only a link, which went to the project's Site URL (`restaurant.localhost:3100`), and asked the stand-in address
too, so a Face ID customer could not add an email. Production needs all of these before launch.

Email sender (Authentication > Emails > SMTP Settings) and its limit (Authentication > Rate Limits > Rate limit for
sending emails, 100 an hour): Supabase's built-in sender is fixed at about 2 emails an hour and cannot be raised, so each
project uses its own sender (pending-issues.md: The code emails need Fasolya's own email sender before launch).
