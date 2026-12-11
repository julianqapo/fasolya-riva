# Restaurant page (`apps/website/app/restaurant/`, fasolya.com and fasolya.com/restaurant/)

**For:** telling a restaurant owner what Fasolya does, where its two apps are, and what it costs, then sending them to
sign up. **Who:** anyone; no login. **Type:** restaurant, the only business type built today (CLAUDE.md section 2, Build
order: restaurant first), so `fasolya.com` itself shows this page (`app/page.tsx`). When hotels, retailers or clinics are
built, each gets its own page here and `fasolya.com` lets the visitor pick their type. Why one page per type: a hotel
owner who reads "tables" and "kitchen" thinks the app is not for them.

**How it is served:** plain files (`output: 'export'`, `apps/website/next.config.ts`), like the staff app. Every page is
real HTML when it is built, in Arabic (the apps' default language), so Google and a link shared on WhatsApp see its words;
a plain React app would send an empty page. The visitor's own language and theme are then drawn in the browser.

## Parts (tabs in the top bar; the floating tab bar on the phone)

| Part | What it shows |
|---|---|
| Home | The promise (one app for the restaurant), the three facts (first month free, no card, no password), **Start free** and **See the features**; beside it "More than an app" (people at other tables can chat, only the two of them read it, and it is deleted for both as soon as one leaves the table; businesses reach each other, marked "Coming soon"), the two apps in one line each, and "Coming soon": hotels, shops, clinics and more. Why "More than an app": it is the purpose of Fasolya, what no other restaurant app does, so it is said on the first screen, not only deep in Features. On an upright tablet it runs across, the two smaller cards under it; on the phone the two apps card steps aside, since the Apps tab shows them (with it, the page ran 74px under the tab bar on a 390×844 phone). |
| Features | Four groups (Daily work, Money, Customers, Safety) of at most five features; the chosen group's list beside the open feature (the phone opens a feature in a sheet). Why groups: 18 features in one list do not fit a phone without scrolling (STRICT SCREEN RULES 15). |
| The apps | `restaurant.fasolya.com` (the owner and staff) and `go.fasolya.com` (customers): who each is for, what it does, and a link to open it; above them, how a restaurant starts in three steps (hidden on the phone, kept in the help). |
| Price | Free (the shop computer, free forever) beside the subscription (15 USD a month, the first month free, no card), from SUBSCRIPTION RULE in `sql/RULES.md`. |

**The features listed** and where each is held: kitchen and printers (PRINT TICKET RULE), working without internet (hybrid
mode, section 2), table bookings (`booking`), unlimited staff, four languages; exact profit by batch, many currencies
(CURRENCY RULE, EXCHANGE RATE RULE: a drawer per currency), suppliers and invoices, customer debts (DEBT CONFIRMATION
RULE), reports and the nightly recount (Daily Reconciliation); online orders, ordering from the table, meeting people
(CUSTOMER CHAT RULE, with chat on or off: point 0), the monthly free gift (GIFT WISH RULE), shopping from other
businesses; the cloud backup (NO BACKUP WITHOUT A SUBSCRIPTION RULE), who did what (`Log`, staff permissions), watching
from anywhere.
- **Businesses reaching each other (selling to and buying from other businesses) is not built yet**, so it is shown as
  "Coming soon" on Home, in Features and in Price (owner, 2026-12-06; replaced: shown as available, 2026-11-28). What it does
  and what must be settled first is in `future-features.md`. Why: a page that shows it as available promises owners
  something they cannot use when they sign up.
- **The chat's words promise only what is true (owner, 2026-12-06):** "only the two of you can read it" and "deleted for
  both of you as soon as one of you leaves the table" (CUSTOMER CHAT RULE: a join ends by Leave table or when the bill
  closes). Never "no one will ever see it" nor "deleted when you leave the restaurant". Why: the developer's admin access
  can technically reach the cloud database and the other person can take a screenshot; and someone who walks out while
  their bill stays open still has the chat until the bill closes.
- **What free means:** the local version on the shop computer is free and always works fully; the subscription pays for
  the cloud (SUBSCRIPTION RULE). So the free plan lists only what runs on the shop computer, and says what it lacks (cloud
  backup, online orders, the customer app, support). Example: a page that said "everything is free" would promise online
  orders that an unpaid business's cloud refuses (`SUBSCRIPTION_EXPIRED`).

## Buttons and links

| Button | What it does |
|---|---|
| A part (Home, Features, The apps, Price) | Shows that part; it slides in. |
| **Start free** | Opens `https://restaurant.fasolya.com` (sign-up is its login page's Owner tab, EMAIL CODE LOGIN RULE). |
| **See the features** | Shows Features. |
| A feature group | Shows that group's features and opens its first one. |
| A feature | Opens it (beside the list; a sheet on the phone). |
| **Open restaurant.fasolya.com** / **Open go.fasolya.com** | Opens that app. |
| Globe | Theme (Light, Dark, Automatic) and language, in a window (the shared `PreferencesBar`), kept in this browser. |
| `?` | The page's help, at the end of the top bar. |

Logic: `useRestaurantPage()` (`restaurant.logic.ts`): the part, the group, the open feature and the windows; no services
(the website reads and writes nothing). Words: `i18n/` in en, ar, syr, ku. Help: `restaurant.help.ts`.

## Three layouts

- **Large screen:** the top bar (Fasolya and "For restaurants", the parts in a pill, globe, Start free, `?`); each part fits
  the screen: Home's promise beside its two cards, the feature list beside the open feature, the two apps and the two
  prices side by side.
- **Tablet:** the same, with 48px targets; upright, Fasolya keeps only its logo, and a part too narrow for its two columns
  (a container query) keeps the list beside a narrower feature, or stacks Home's cards under the promise.
- **Phone:** a slim row (Fasolya, globe, `?`), the part's large title and its line (on Home the promise's line, "Orders,
  kitchen, stock and exact profit…", never a second copy of the three facts under it: 2026-12-11), the part in one column, and the floating
  tab bar. Measured with no page scroll and no part scrolling at 390×844 and up in all four languages; smaller phones
  scroll only inside the part.

The browser tab's title follows the visitor's language ("Fasolya — Run your restaurant with one app"); the server's Arabic
title stays for Google and shared links. Why: an English page sat under an Arabic tab (2026-12-11).
