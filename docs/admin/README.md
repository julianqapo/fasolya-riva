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
  site may frame it (`X-Frame-Options: DENY`). Why: its address is not a secret, but nothing about it should be found.
- Plain files (static export), like the staff app (CLAUDE.md section 2, How each app is served): every read and change is a
  database function called from the browser with the admin's login. Why: nothing runs on a server, so nothing there can
  read every business by mistake; the database checks the admin on every call (`fn_admin_login`).
- Always the cloud: `services.container.ts` reads the Supabase address and key from the environment, like the other apps,
  and never a shop PC. Why: the admin tables are cloud only, and a hybrid business's cloud copy is what the team sees.

## Login

Email code only, never a password (sql/RULES.md: EMAIL CODE LOGIN RULE): the email, the 6 digits, then `admin_sign_in`.
- A login that is not an admin gets NO_PERMISSION and is logged out. Why: an owner's email code is a real login of the
  same project, so the screen must not keep it as if it were an admin's.
- Every change (a month, an admin, an alert email) needs a code from the last 10 minutes (ADMIN_CODE_NEEDED). The app
  then opens "Confirm it's you" (`app/fresh-code.tsx`), sends a new code, and after it is checked sends the same change
  again, with the same request key. Why: a laptop left open in a café must not be able to switch off an admin or add months.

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

## Deploying (owner's steps, not done yet)

1. Vercel: a new project `fasolya-admin` on this repo, Root Directory `apps/admin`, with "Skip deployments when there are
   no changes to the root directory or its dependencies" on, and the same environment values as `fasolya-staff`
   (`NEXT_PUBLIC_SUPABASE_URL`, `NEXT_PUBLIC_SUPABASE_PUBLISHABLE_KEY`, `NEXT_PUBLIC_VAPID_PUBLIC_KEY`).
2. Domain: `admin.fasolya.com` on that project; in Cloudflare a `CNAME admin → cname.vercel-dns.com` (DNS only). The
   wildcard `*.fasolya.com` rule that sends unknown names to "Page not found" must leave `admin` alone, as it does `go`.
3. Supabase Auth: add `https://admin.fasolya.com` and `http://admin.localhost:3500` to the allowed return addresses.
4. Database: the admin migrations (0378 onward) reach the development database by the push to `main`, and production by
   the Release workflow; until then every page but the login answers "Something went wrong".
5. The first admin: added by a migration or by an existing admin in Settings (sql/RULES.md: ADMIN TABLE RULE).

## Tests

- The shared checks walk this app like the others: help marks and questions, words in four languages, error words, design
  rules (`shared/ui/*.test.ts`).
- `shared/services/supabase/admin.int.test.ts`: skipped until the admin functions are on the development database and an
  admin's email code can be received in a test; the database side is tested in `sql_test/`.
