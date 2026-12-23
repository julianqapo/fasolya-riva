# Email templates (`cloud/email-templates/`)

The emails Supabase Auth sends, in Fasolya's look (sql/RULES.md: EMAIL CODE LOGIN RULE). They live here so every
Supabase project (development, production) gets exactly the same email; a change is made here first, then pasted.

| File | Supabase template (Authentication > Emails > Templates) |
|---|---|
| `login-code.html` | Magic Link |
| `signup-code.html` | Confirm signup |
| `email-change-code.html` | Change Email Address |

**One language per email (owner, 2026-12-13).** Each email, and its subject, is written in all four languages and shows
only the person's: the language kept on their Supabase login (`user_metadata.language`, which a template reads as
`{{ .Data }}`), else Arabic, the app's default. How it gets there (`keepEmailLanguage`, `shared/services/supabase/email-code.ts`):
- a first code request keeps the language on screen (Supabase keeps it only when the request makes the login), so a new
  owner or customer gets their very first code in it;
- the app copies the language the person saved on their account (`staff.language`, `customer.language`) onto the login
  on every sign-in and every change of language, in both apps;
- a Face ID account that never chose a language gets its "Add email" code in the language on screen.
Why the app copies it, not the database: Supabase lets no database function write its logins (the owner chose this,
2026-12-13). The one gap, accepted by the owner: an owner who changes language while signed in with the shop PC username
and password gets their next code email in the old language, until they next sign in with their email. The same email as
both owner and customer: the language picked last, in either app, wins. Example: Lana sets Kurdish; her next login
code, read on her PC, is in Kurdish only. Why: a code email in two languages that are not the reader's looks like it was not meant for them.

Each template begins with its strings in Arabic, then sets them again for en, syr and ku, and one layout below uses them:
a change to the look is made once for all four. The Syriac and Kurdish words come from the apps' login and account pages;
someone who reads them checks them before launch (pending-issues.md).

Subjects, pasted into each template's Subject field (one line each; Supabase takes at most 255 characters):
- Magic Link: `{{$l:=""}}{{with .Data}}{{$l = print .language}}{{end}}{{if eq $l "en"}}Your Fasolya login code{{else if eq $l "syr"}}ܪܡܙܐ ܕܡܥܠܬܐ ܠܦܐܣܘܠܝܐ{{else if eq $l "ku"}}کۆدی چوونەژوورەوەی فاسۆلیا{{else}}رمز الدخول إلى فاصوليا{{end}}: {{.Token}}`
- Confirm signup: `{{$l:=""}}{{with .Data}}{{$l = print .language}}{{end}}{{if eq $l "en"}}Your Fasolya sign-up code{{else if eq $l "syr"}}ܪܡܙܐ ܕܡܟܬܒܢܘܬܐ ܒܦܐܣܘܠܝܐ{{else if eq $l "ku"}}کۆدی خۆتۆمارکردنی فاسۆلیا{{else}}رمز التسجيل في فاصوليا{{end}}: {{.Token}}`
- Change Email Address: `{{$l:=""}}{{with .Data}}{{$l = print .language}}{{end}}{{if eq $l "en"}}Confirm your Fasolya email{{else if eq $l "syr"}}ܪܡܙܐ ܕܐܝܡܝܠ ܒܦܐܣܘܠܝܐ{{else if eq $l "ku"}}کۆدی ئیمەیڵی فاسۆلیا{{else}}رمز تأكيد بريدك في فاصوليا{{end}}: {{.Token}}`

A new owner's first code comes in the Confirm signup email (their account is made with it); every later code in the
Magic Link email. Each shows the 6-digit code (`{{ .Token }}`), to type on any device (the email opened on a phone, the login on the PC),
and a button (`{{ .ConfirmationURL }}`) that logs in on the device where the email is opened. The button returns to
the login page it was asked from, so every address the app runs on must be allowed in Authentication > URL
Configuration > Redirect URLs: `https://*.fasolya.com/**` on production; `http://*.localhost:3100/**` and `https://*.dev.fasolya.com/**` (the development
copies, CLAUDE.md section 1, Web addresses) on development.

The Change Email Address email has the code only: a customer who made their account with Face ID adds an email on Account
and types the code there (sql/RULES.md: PASSKEY SIGN-UP RULE point 6).

Settings to set in every project (Authentication > Providers > Email): Email OTP expiration 600 seconds (10 minutes),
Email OTP length 6, and "Secure email change" off. Why the last: on, Supabase also sends a code to the old address, and a
Face ID account's old address is a stand-in no inbox receives, so its email could never be added. Why: the app's code box takes exactly 6 digits; the development project
was on 8, so every typed code failed. On the development project: the login and sign-up templates pasted 2026-11-26; the
Change Email Address template pasted and "Secure email change" turned off 2026-12-13; all three in four languages 2026-12-13. Why: until then Supabase sent its own
email with only a link, which went to the project's Site URL (`restaurant.localhost:3100`), and asked the stand-in address
too, so a Face ID customer could not add an email. Both projects have all of these (production since launch, 2026-12-21).

Email sender (Authentication > Emails > SMTP Settings) and its limit (Authentication > Rate Limits > Rate limit for
sending emails, 100 an hour): Supabase's built-in sender is fixed at about 2 emails an hour and cannot be raised, so each
project uses its own sender: Resend (`smtp.resend.com`, port 465, user `resend`, sender Fasolya `support@fasolya.com`), on
both projects since launch (2026-12-21).

Who may send as fasolya.com (the domain's DNS at Cloudflare; owner, 2026-12-22): only Resend (the codes and the admin
alerts) and Microsoft 365 (the support mailbox). Each signs its emails with its own key (`resend._domainkey`,
`selector1._domainkey` and `selector2._domainkey`), and `_dmarc.fasolya.com` is `v=DMARC1; p=reject;`: an email that
says it is from fasolya.com and carries neither signature is refused by the receiver's mail service. Why: it was
`p=none`, which only watches. Example: someone sends Riva "Your Fasolya code" from their own server with a link to a
fake login page; her mail service was told to let it through, and is now told to refuse it. A new service that sends as fasolya.com (a newsletter tool, a
help desk) gets its own key in the DNS first, or every email it sends is refused.
