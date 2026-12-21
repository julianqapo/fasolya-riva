# Admin app (`apps/admin/`)

**What it is:** the app Fasolya's own team opens to watch every business, on every type, at one address: how many signed
up, who pays, who works this week, each shop PC's health, the errors, the alerts and the nightly backups. It also adds a
paid month by hand until the payment gateway exists (owner, 2026-12-20).
Why its own app: an owner or a waiter must never download or see screens that read every business; the staff and
customer apps never import it, and it never imports them (CLAUDE.md section 1).

**Who uses it:** only the emails in `admin_user` (sql/RULES.md: ADMIN TABLE RULE). Anyone else who logs in sees "This
email is not an admin of Fasolya" and is logged out on that device.

## Address

- `https://admin.fasolya.com`. While developing: `http://admin.localhost:3500` (`npm run dev:admin`; `npm run build:admin`
  builds it). Why port 3500: 3100 to 3400 are the staff app, the customer app, the website and the shop PC.
- Never in search engines: `noindex` on every page and an `X-Robots-Tag` header (`apps/admin/vercel.json`), and no other
  site may frame it (`X-Frame-Options: DENY`, one of the security headers every app sends: CLAUDE.md section 2, SECURITY
  HEADERS RULE; this app may use neither the camera nor the location). Why: its address is not a secret, but nothing about it should be found.
- Plain files (static export), like the staff app (CLAUDE.md section 2, How each app is served): every read and change is a
  database function called from the browser with the admin's login. Why: nothing runs on a server, so nothing there can
  read every business by mistake; the database checks the admin on every call (`fn_admin_login`).
- Always the cloud: `services.container.ts` reads the Supabase address and key from the environment, like the other apps,
  and never a shop PC. Why: the admin tables are cloud only, and a hybrid business's cloud copy is what the team sees.

## Login

Email code only, never a password (sql/RULES.md: EMAIL CODE LOGIN RULE): the email, the 6 digits, then `admin_sign_in`.
- A login that is not an admin gets NO_PERMISSION and is logged out. Why: an owner's email code is a real login of the
  same project, so the screen must not keep it as if it were an admin's.
- An admin switched off or deleted while their app is open is logged out at the app's next call that answers "not an
  admin" (NO_PERMISSION, EMAIL_LOGIN_NEEDED: `shared/services/supabase/admin.ts`), and the app asks again every minute and
  when it comes back to the front (`app/session.tsx`). Why: the database refused them at once, but the open app stayed on
  its pages with an error under every read. Example: support deletes Omar; his laptop, open on Businesses, shows the login.
- Every change (a month, an admin, an alert email) needs a code from the last 10 minutes (ADMIN_CODE_NEEDED). The app
  then opens "Confirm it's you" (`app/fresh-code.tsx`), sends a new code, and after it is checked sends the same change
  again, with the same request key. Why: a laptop left open in a café must not be able to switch off an admin or add months.
  The code is always checked, also when Confirm is tapped again after no answer (`verifyEmailCode`'s `recheck`). Why: this
  device is already signed in as that email, and its old login has its old code time. Example: Confirm got no answer;
  Confirm again closed the window on the old login, and the change was then refused again. Now the window says the code is
  wrong or used (the lost try used it) and the admin sends a new one.

## Pages

| Page | What it is for |
|---|---|
| [Login](login/README.md) | email code login, for admins only |
| [Overview](overview/README.md) | businesses counted (all or one type), the backups, the alerts, the shop PCs with a problem |
| [Businesses](businesses/README.md) | every business, its status and months; add a month paid by hand, take one back |
| [Shop PCs](shop-pcs/README.md) | every shop PC: version, last time it reached the cloud, changes not sent, errors, health |
| [Errors](errors/README.md) | `system_error_log` grouped by code and business, each group's last 20 rows |
| [Alerts](alerts/README.md) | what the alert job raised; the ones shown are marked seen |
| [Settings](settings/README.md) | admins, alert emails, this device's notifications, what every admin did |

The side menu shows Fasolya's mark (`AppLogo`), not a business's initials (`AppShell`'s `badge`), and the unseen alerts as a
count on Alerts, read again every minute.

## Look

"Apple-like + Blanc menu", like the other apps (CLAUDE.md section 6, The look), with its own `themes/` (Light and Dark,
copied from the restaurant's). **Not designed in `parked/apple-design/` first**: the owner asked for the whole app at once
(2026-12-20); the pages reuse the shared parts (Table, Modal, TileStrip, ChipSelect, SearchField, ListRow) so they look
like the staff app, and should be tried in the design studio when the owner wants changes.

## Who can even load it: Cloudflare Access (owner, 2026-12-20)

`admin.fasolya.com` sits behind Cloudflare Access (Zero Trust, Free plan; app "Fasolya admin", policy "Fasolya team only").
Every address under it, page or file, first goes to Cloudflare's own sign-in (team address
`hidden-union-b999.cloudflareaccess.com`), which emails a one-time code only to the addresses on the policy:
support@fasolya.com for now. Anyone else never receives a single file of the app, also not by asking Vercel directly
around Cloudflare (Deploying, step 7). Then the app's own email code (ADMIN LOGIN RULE) is the second lock.
Why: the owner wants no trace of the app for anyone who looks; the repo and every HTTPS certificate are public, so the
name cannot be hidden, but nothing behind it can be loaded. Example: someone finds `admin.fasolya.com` in the
certificate logs; they get Cloudflare's "enter your email" page, and a code is never sent to their address.
- A new admin needs both: added in the app's Settings, and their email added to the Access policy (Cloudflare dashboard,
  Zero Trust → Access → Applications → Fasolya admin → policy "Fasolya team only").
- The redirect rule that sends unknown `*.fasolya.com` names to "Page not found" leaves `admin.fasolya.com` out
  (docs/staff/unknown-address/README.md), or it would redirect before Access runs.
- Not in search: `noindex` in every page (`app/layout.tsx`) and in a header on every file (`vercel.json`).
- The install file (`manifest.webmanifest`) is linked with `crossOrigin="use-credentials"` (`app/layout.tsx`), so the browser
  fetches it with the Access login, like every other file. Why: a browser fetches the install file with no login unless the
  link says so; Access then sent it to its sign-in page and the app could not be installed. Example: on an iPhone, only the
  installed app gets notifications, so no alert ever reached the admin's phone. Next.js adds it itself only on preview copies.

## Deploying (done 2026-12-20)

1. Vercel: project `fasolya-admin` on this repo, Root Directory `apps/admin`, install `cd ../.. && npm ci` (the workspace
   root, as `fasolya-staff`; without it the build finds no TypeScript), "Skip deployments when there are no changes" on,
   and the same three environment values as `fasolya-staff` (`NEXT_PUBLIC_SUPABASE_URL`,
   `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`, `NEXT_PUBLIC_VAPID_PUBLIC_KEY`). Deployment Protection is on for every
   `.vercel.app` address but one: Vercel serves the project's own `fasolya-admin.vercel.app` as a domain, unprotected, so
   `vercel.json` sends it to `admin.fasolya.com`. Why: otherwise anyone could open the app around Cloudflare Access.
2. Domain: `admin.fasolya.com` on that project; in Cloudflare `CNAME admin → 275eba716fa8304f.vercel-dns-017.com`,
   **proxied** (orange cloud), unlike the other apps' records. Why: Access only guards what passes through Cloudflare; a
   DNS-only record would send people straight to Vercel. A second Access app lets only
   `admin.fasolya.com/.well-known/acme-challenge` through (bypass), so Vercel can still renew the certificate.
3. Supabase Auth return addresses: not needed, since the admin types the 6-digit code and never follows a link
   (shared/services/supabase/email-code.ts). Add `https://admin.fasolya.com` only if the email ever carries a link.
4. Database: the admin migrations (0378 to 0391) are on the development database since the pushes of 2026-12-20; production
   gets them from the Release workflow.
5. The first admin: added by a migration or by an existing admin in Settings (sql/RULES.md: ADMIN TABLE RULE).
6. Alerts by email and push: the development project has the Vault secrets `admin_alert_url`, `admin_alert_key` and the
   Edge secrets `ADMIN_ALERT_KEY`, `RESEND_API_KEY` (a send-only Resend key for fasolya.com) since 2026-12-20
   (cloud/functions/README.md). Emails reach only the addresses saved in Settings, and pushes only devices an admin turned
   on: with none, an alert is marked sent and stays on the bell. Production has its own since launch (2026-12-21).
7. Only through Cloudflare (owner, 2026-12-20): the Vercel project refuses every request that does not come from one of
   Cloudflare's own addresses, or that asks for any name but `admin.fasolya.com` or its development copy
   `admin-dev.fasolya.com` (fasolya-admin → Firewall → custom rule "Only through Cloudflare Access": IP Address is not any
   of the 22 ranges at cloudflare.com/ips, OR Hostname is not any of `admin.fasolya.com`, `admin-dev.fasolya.com` → Deny). Why: Vercel answers `admin.fasolya.com` to whoever asks its own address, so Access
   could be skipped. Example: someone points the name at Vercel's address on their laptop
   (`curl --resolve admin.fasolya.com:443:76.76.21.21`); before, they got every file of the app; now Vercel answers 403.
   Why the name too: a Cloudflare Worker on anyone's account also comes from Cloudflare's addresses; it can reach
   Vercel's own names (`fasolya-admin.vercel.app`, each deployment's), never `admin.fasolya.com` without passing Access.
   The certificate keeps renewing: its check comes through Cloudflare (the bypass app of step 2). If Cloudflare ever adds
   a range (cloudflare.com/ips), add it to the rule, or visitors who reach Cloudflare there get 403. To undo: switch the
   Vercel rule off. (Replaced the same day: a secret header Cloudflare added and Vercel checked, whose value had to be
   typed by hand into Vercel.)
8. The development copy `admin-dev.fasolya.com` (owner, 2026-12-21; CLAUDE.md section 1, Web addresses): the same project's
   domain on the branch `dev` (Preview values: the development database), in Cloudflare `CNAME admin-dev →
   275eba716fa8304f.vercel-dns-017.com`, proxied, and guarded the same way: both Access apps of step 2 list it, Cloudflare's
   "Page not found" rule lists it as ours (docs/staff/unknown-address/README.md), and step 7's Vercel rule lets it through
   by name. Its alert emails come from the development project (`ADMIN_APP_URL`, cloud/functions/README.md). Why
   `admin-dev` and not `admin.dev`: Cloudflare's certificate covers one level of name, so a proxied `admin.dev` had none.

## Tests

- The shared checks walk this app like the others: help marks and questions, words in four languages, error words, design
  rules (`shared/ui/*.test.ts`).
- `shared/services/supabase/admin.int.test.ts`: "Confirm it's you" after a lost answer runs on the development copy of the
  cloud database (`dev-cloud.int.ts` keeps the email code for the test); the rest is skipped until the admin functions are on
  the development database; the database side is tested in `sql_test/`.
- `shared/services/supabase/push-forget.test.ts`: an admin signing out with no internet gives up the device's alerts.
