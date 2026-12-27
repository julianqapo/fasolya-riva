# Login (`apps/staff/app/login/`)

What it is for: signing in to the staff app on a device. Outside the business-type groups: every type logs in the
same way.

- Two tabs, Owner and Staff (the last one used is remembered on the device):
  - Owner: their email and a 6-digit code sent to it; there is no password (sql/RULES.md: EMAIL CODE LOGIN RULE).
    The database adds their business and staff row to the login (`custom_access_token_hook`).
  - Staff (and the owner's POS login): the business's link name (remembered on the device: a tablet stays at one
    business), username and password, with the eye to show it. Checked by the signing function
    (`cloud/functions/staff-login`, TOKEN SIGNING RULE; staff never get Supabase accounts); the login lasts 12 hours
    (STAFF TOKEN RULE) and the device goes back here when it ends.
    On a shop PC's own address (`<slug>.local.fasolya.com`, its emergency `.local` name or its number on the Wi-Fi:
    `app/local-address.ts`) only username and password (owner, 2026-12-05): the app sends no link name and the PC uses its own
    (shop-pc/server/src/tablets/proxy.ts: `withOwnSlug`; a cloud business's PC puts it in before passing the login on to the cloud). A
    link name sent anyway is still checked: another business's is a wrong login. Why: the PC serves one business, so the field
    only added typing and a way to get it wrong. Example: a new waiter typed "Riva " and was told the login was wrong although
    the password was right. `restaurant.fasolya.com` keeps the field: one address for every restaurant.
- The whole app is closed to a device that is not signed in (`app/auth-gate.tsx`, in the root): every address except
  `/login`, `/setup` and `/unknown-address` shows only "Loading…" until the login is known, then goes
  to `/login/?next=<the address>` and comes back after. `/` goes to the type's home page. Tested
  (`auth-gate.test.ts`): only `/login`, `/setup` and "Page not found" are open. An address that is not a Fasolya app
  (`foo.fasolya.com`) goes to "Page not found" first (docs/staff/unknown-address/README.md).
- **Who is signed in could not be read (2026-12-04, `app/session.tsx`, `app/not-checked.tsx`):** when the cloud or the shop PC
  does not answer, nobody is taken for signed out: in place of the page it says "Could not check your sign-in", why, with Try
  again; it also reads again by itself every 10 seconds and when the network is back, then opens the page asked for. "Log in
  again" logs this device out, the way out when the cause never passes. Only an answer ("nobody", or a login the server
  refuses) opens the login page (`shared/services/sign-in.ts`). Its help: `notCheckedHelp` (`error-help.ts`); guard:
  `error-pages.test.ts`. Example: a waiter opens the app at the far table where the Wi-Fi is weak; one read failed and the app
  asked for their password in the middle of service.
- After logging in: back to the page in `?next=`, with what it asked for (`?id=412`), only when it is a page of this app
  (`login.next.ts`, tested; the browser's own reading of the link decides, 2026-12-04: a hidden tab passed the old check of the
  first letters and opened another site, e.g. a copy of this login page asking for the password), else
  the type's home page (`business-types/restaurant.ts`). Already signed in: the page goes straight on.
- **Download the shop computer app** (under the card, both tabs): opens fasolya.com's Download window in the app's language
  (`downloadPage`, `unknown-address.logic.ts`; docs/website/restaurant/README.md, Download). Not on a shop PC's own address, where
  it is already installed, nor while a new owner creates their business. Why (owner, 2026-12-21): whoever opens
  `restaurant.fasolya.com` on the shop's computer must find the version for it there. Example: Riva opens the address on her new
  mini-PC; without it she would have to know that the file is on another site.
- An account of another business type is told its own address (`(shared)/layout.tsx`).
- Log out: at the bottom of the menu on every signed-in page (`staff-shell.tsx`), with its help. It ends the login on this device
  only, also with no internet (2026-12-04). Why: without internet the owner's login stayed on the tablet, and whoever opened it
  next was the owner; with internet, logging out on the tablet also logged out the owner's phone at home.
- A login the database stops accepting (LOGIN_AGAIN, STAFF_INACTIVE) signs the device out, and the guard sends it here.

## A new owner (sign-up)
The Owner tab is also how owners sign up (EMAIL CODE LOGIN RULE point 1): an email with no account gets its code and an
account at once; after the code, an email with no business sees "Create your business":
- the business's name; its link name for customers (suggested from the name, shown as `go.fasolya.com/<link>`,
  checked as the database does: `login.business.ts`, tested); the base currency, never chosen for them, with the reason
  shown, and "Create my business" off until it is chosen (BASE CURRENCY IS A REQUIRED SIGN-UP STEP); the time zone (the
  device's own picked, each city shown with its clock now, "Toronto · 10:36", and changed there if it is wrong). "Create
  my business" first opens the window "Check your time zone": the city and its clock, a highlighted line that it can never
  be changed, why, and the tick "I checked my time zone: Toronto, now 10:36…"; its Create stays off until it is ticked, and
  the tick is cleared each time the window opens. A refusal (link name taken…) closes it and shows on the page (owner,
  2026-12-20; a window because the warning on the page made the step taller than a phone, a tablet held sideways and a
  1280×800 laptop). Why: `business.timezone` is set only by `register_business`
  and nothing changes it later, and it sets the business's day. Example: Riva Test was made on Baghdad while its owner
  works in Toronto, and every time on the Dashboard read 8 hours ahead of their clock;
- "Use another email" logs out of that email and starts again;
- the business type is the address (register_business); while developing, open `http://restaurant.localhost:3100`;
- an owner who closed the browser after the code lands on this step again (`pendingOwner`).

How it looks (owner, 2026-11-27: "use the space"; every size measured with no page scroll):
- The card's header says "Create your business" with its line (they cross-fade from "Log in"); Owner | Staff and its
  line close smoothly (they mean nothing once signed in); Fasolya's mark glides beside its name in a slim top row, level
  with the help button.
- The card widens (desktop 960px, tablet 900px, either way up) and the step sits in two columns, by a container query
  on the card: the form (who is signed in, name, link, currency and time zone side by side, the button) and the "Your
  base currency" card: a header band, one short line per fact with its icon, and the advice "Choose the currency you
  keep your accounts in" set apart. Why: the old single paragraph in a 440px card was a wall of text and pushed the
  button off the screen.
- Phone: one column; the currency card folds to its header (tap to open, remembered on the phone, its help
  `currency-why`), so the whole step fits a 390×844 phone. On a smaller phone (375×667, 360×600) the card scrolls inside
  itself; the page never scrolls.
- The time zone shows its city ("Asia/Baghdad" → "Baghdad"), so it is never cut in the middle in Arabic.
Answers: NAME_REQUIRED, SLUG_INVALID, CURRENCY_REQUIRED (before sending), SLUG_TAKEN, EMAIL_TAKEN, EMAIL_NOT_VERIFIED,
LOGIN_UNAVAILABLE (the business was made but the login could not load it: the access token hook is off).

## Get the Android app
On an Android device at a shop PC's address, under the card, where the cloud's login has "Download the shop computer app" (`AndroidAppLink`;
owner, 2026-12-22). It opens the shared install window: the Android app or the web app, each with when to use it. Shown only once a version
is published (`shared/ui/android-app.ts`; docs/staff-android/README.md).

## Staff answers
WRONG_LOGIN (the same for a wrong link name, username or password; on a shop PC "The username or password is wrong",
`error.WRONG_LOGIN_PC`, since it shows no link name), LOGIN_BLOCKED ("try again in N min", from the
database's time), LOGIN_SLOWED (on a shop PC only: this username was guessed 20 times in 15 minutes, so a device this
person has not logged in on in the last 7 days gets one try a minute, and the message says to wait a minute or use a tablet in daily use; LOGIN TRY LIMIT RULE
point 7, 0397. The shop PC knows a device by its address or by the name its browser keeps for itself and sends with the login,
`shared/services/device-name.ts`, 0400. Why: the router changes addresses; after a power cut every tablet had a new one
and none was known), BUSINESS_CLOSED, STAFF_INACTIVE, LOGIN_UNAVAILABLE (the function is not set up or failed),
STAFF_FIELDS_REQUIRED (checked before sending; on a shop PC `error.STAFF_FIELDS_REQUIRED_PC`, without the link name), OFFLINE, TIMEOUT.

## The owner's two steps
1. Email, then "Send me a code". A new email creates an account and continues to "Create your business" above (EMAIL CODE LOGIN RULE point 1).
2. One slim bar says "We sent a 6-digit code to …" with the email under it and "Use another email" at its end (so
   the code field and the button get the height); then the code field (large, spaced digits; the phone offers the code from the email by
   itself, `one-time-code`); the sixth digit logs in by itself; Log in for a pasted code; "Use another email" goes
   back; "Send the code again" works once a minute and counts down. Send again and Log in share the last row (Send
   again at the reading start, Log in at the end), like a window's footer.
The step change slides in from the reading direction. Each request runs once (busy and a lock); what was typed stays
on a failure.

## Every answer
CODE_TOO_SOON (this email asked again within the minute), EMAIL_LIMIT (the email sender has sent all it may this hour:
Supabase's built-in one allows only a few), SIGNUPS_CLOSED (the project takes no new accounts), INVALID_VALUE (not an
email), WRONG_CODE (wrong or older than 10 minutes), LOGIN_BLOCKED, OFFLINE, TIMEOUT, FIELDS_REQUIRED and
CODE_REQUIRED (checked before sending), anything else UNKNOWN.

## The email (the code and a button)
`cloud/email-templates/login-code.html` (Supabase's Magic Link template) and `signup-code.html` (Confirm signup):
Fasolya's mark, the code large in a tinted box (to type on any device), then a button that logs in on the device where
the email is opened (it returns to this login page, which goes on as after a typed code), in the owner's own language only
(the one on this screen for a first sign-up; owner, 2026-12-13), "expires
in 10 minutes; ignore it if you did not ask". Pasted into each Supabase project; see `cloud/email-templates/README.md`.

## Layouts (THREE APPS, ONE PER SCREEN; centred: owner, 2026-11-27)
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27). Every size is one column in the middle of the screen:
Fasolya's mark, name and line ("Orders, tables and the kitchen, in one app."); then the login in its own card ("Log in"
at the reading start with its `?` at the end, Owner / Staff as Apple's segmented switch, one line on how it works, the
form, the button centred under it: owner 2026-11-28; on the code step it shares a row with Send again); then the theme and language in a
card of their own, two labelled rows split by a line. It fades and rises in when the page opens. Under the login, the theme and language card
(`PreferencesBar`): the same choices as inside the app, saved in this browser for next time.
- Desktop: a compact card, 400px (the studio's).
- Tablet (either way it is held): a larger mark and a wide card, 520px, touch-sized fields and buttons.
- Phone: the column fills the width, the cards with smaller padding; tall fields and button within thumb reach.
The whole page fits the screen on every size, phones included, with no page scroll (FITS THE SCREEN): every size
(the mark, gaps, padding, type) follows the screen's height, and on short screens the less important lines step aside
first: the tagline below 700px of height, the hint below 780px (the mark then sits beside the name, the tagline under the name); the "Log in" header
always stays, since it holds the help button. When the content is still longer (the sign-up step), the login card scrolls
inside itself. Measured with no overflow at 360×600, 375×667, 390×844, 430×932, 820×1180, 1180×820, 1024×768, 1280×680
and 1440×900.
Under the tabs, one line says how the chosen way in works ("We email you a 6-digit code. No password." / "Use the
username and password your owner gave you."), cross-fading when the tab changes.

## Files
`page.tsx`, `login.logic.ts` (`useLogin`), `login.next.ts` and `login.test.ts`, `login.view.desktop.tsx` /
`.tablet.tsx` / `.phone.tsx`, `login.view.shared.ts`, `login.sections.tsx` (brand, header, the two steps),
`login.module.css`, `login.help.ts` (three "How do I …?" questions: log in as the owner, as staff, create my business;
CLAUDE.md section 7, HELP IS QUESTIONS), `i18n/`.

## Services
`useServices().auth.sendOwnerCode`, `verifyOwnerCode` and `signInStaff` (`shared/services/auth.ts`); the session
from `app/session.tsx`.
