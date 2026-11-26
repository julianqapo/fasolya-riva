# Email templates (`cloud/email-templates/`)

The emails Supabase Auth sends, in Fasolya's look (sql/RULES.md: EMAIL CODE LOGIN RULE). They live here so every
Supabase project (development, production) gets exactly the same email; a change is made here first, then pasted.

| File | Supabase template (Authentication > Emails > Templates) | Subject |
|---|---|---|
| `login-code.html` | Magic Link | `رمز الدخول {{ .Token }} · Your Fasolya login code` |
| `signup-code.html` | Confirm signup | `رمز التسجيل {{ .Token }} · Your Fasolya sign-up code` |

A new owner's first code comes in the Confirm signup email (their account is made with it); every later code in the
Magic Link email. Each shows the 6-digit code (`{{ .Token }}`), never a link, so a code typed on a tablet works even when the email was
opened on a phone.

Settings to set in every project (Authentication > Providers > Email): Email OTP expiration 600 seconds (10 minutes),
Email OTP length 6.
