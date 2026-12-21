# Page not found (`apps/staff/app/unknown-address/`)

What it is for: an address on fasolya.com that is not a Fasolya app (owner, 2026-11-29). Example: someone types
`restaurnt.fasolya.com` or `foo.fasolya.com`; instead of the browser's "can't reach this site" they see Fasolya's own
page, the address they typed, and a way to the website. Why: a person who mistypes the address must still find the app.

- Who sees it: anyone, signed in or not (`auth-gate.paths.ts`: it is open like the login). Every business type: it sits
  outside the type groups.
- What it shows: Fasolya's mark and name; a card with "Page not found" and one line ("This address is not a Fasolya
  app"), the `?` at the end of its header; the address that was typed, set apart; two short lines (check the address,
  the website links to every app); one button, **Go to fasolya.com** (`go-to-website`), which opens https://fasolya.com.
  Under it the theme and language (`PreferencesBar`), as on the login.
- How a person gets here, two ways:
  1. **Cloudflare** (most addresses): `*.fasolya.com` is a proxied wildcard record, and one redirect rule sends every
     address that is not ours to `https://restaurant.fasolya.com/unknown-address/?from=<that address>`. Why
     Cloudflare: Vercel serves a wildcard domain only when Vercel runs the DNS, and ours is on Cloudflare (CLAUDE.md
     section 2, Local address and HTTPS). The rule lists the addresses that are ours (the website, `www`, `go`, every
     type's address, and `admin` with its development copy `admin-dev`, which Cloudflare Access guards: docs/admin/README.md); a
     shop's `<shop>.local.fasolya.com` and the other development copies (`restaurant.dev`, `go.dev`, `dev`: CLAUDE.md section 1,
     Web addresses) have their own records and never reach the rule.
  2. **The app itself**: an address `<name>.fasolya.com` whose first part is not a type, and that is not a shop's
     `<shop>.local.fasolya.com`, opens this page before anything else (`auth-gate.tsx`, `isUnknownAddress`, tested in
     `auth-gate.test.ts`). Why both: an address that reaches the app some other way still never shows the login of a
     business type that does not exist.
- The address shown: `?from=` when it is an address name, else the page's own address when that is the unknown one;
  anything else in the link is ignored, so a link cannot make the page say something else
  (`unknown-address.address.ts`, tested in `unknown-address.test.ts`).
- Logic: `useUnknownAddress()` (the address, `openWebsite`). No services, no database: nothing is read or written.
- Layouts: one centred column on every size (Fasolya above the card, the theme and language under it), as the login.
  Desktop: a 420px card and a 34px button. Tablet: 480px and a 48px touch button. Phone: the card fills the width
  between the safe areas, the 48px button under the thumb. On a short screen Fasolya's name steps aside first.
  Measured on every size of docs/shared/ui/test-checklist.md, in all four languages, light and dark: the page never
  scrolls and nothing is cut.
- Help (`unknown-address.help.ts`): "How do I …?" questions (CLAUDE.md section 7, HELP IS QUESTIONS).
