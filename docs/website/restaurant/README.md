# Restaurant page (`apps/website/app/restaurant/`, fasolya.com and fasolya.com/restaurant/)

**For:** telling a restaurant owner what Fasolya does, where its two apps are, and what it costs, then sending them to
sign up. **Who:** anyone; no login. **Type:** restaurant, the only business type built today (CLAUDE.md section 2, Build
order: restaurant first), so `fasolya.com` itself shows this page (`app/(ar)/page.tsx`, and `app/[lang]/page.tsx` in the other languages). When hotels, retailers or clinics are
built, each gets its own page here and `fasolya.com` lets the visitor pick their type. Why one page per type: a hotel
owner who reads "tables" and "kitchen" thinks the app is not for them.

**How it is served:** plain files (`output: 'export'`, `apps/website/next.config.ts`), like the staff app. Every page is
real HTML when it is built, so Google and a link shared on WhatsApp see its words; a plain React app would send an empty
page. Each language has its own address and is built in its own words (owner, 2026-12-12): Arabic, the apps' default, at
`fasolya.com/`, and `/en/`, `/syr/`, `/ku/` (`app/[lang]/`), each with its own root layout (`app/root.tsx`), so `<html>`
carries the right language and direction from the first byte. Choosing another language in the theme-and-language window
opens its address. A visitor who opens `fasolya.com/` is sent to their own language's address: the one they chose before on
this browser, or on a first visit their device's own language when the site has it (owner, 2026-12-12, `app/first-language.ts`;
Arabic or a language the site lacks stays on `fasolya.com/`). Search engines and link previews are never sent anywhere, so
Google always reads the Arabic page there; nothing is remembered for the visitor until they choose. Example: an English phone in
Toronto lands on `fasolya.com/en/`, a Kurdish phone in Erbil on `fasolya.com/ku/`. The
theme is still drawn in the browser. Why an address per language: Google reads the HTML once; with the language switched
only in the browser, only Arabic could be found, and a search in English found nothing. `/restaurant/` is the same page in
Arabic and names `fasolya.com/` as the one to show (canonical).

## Search engines (`app/site.ts`, owner 2026-12-12)

| What | Where | Why |
|---|---|---|
| Title and line per language | `siteMetadata` (`site.ts`), from the page's own words (`hero.title`, `hero.line`, the three facts) | The words Google shows under the link, in the searcher's language. |
| One address per page, and its three other languages | `canonical` and `hreflang` on every page, `x-default` = `fasolya.com/` | Google shows each searcher their own language's page and never counts the four as copies. |
| What Fasolya is | `siteData`: schema.org `SoftwareApplication`, its features by name, the free version and the monthly price (`MONTHLY_USD` in `restaurant.content.ts`, the same number Price shows) | Google can show the price and what it is beside the link; the page itself shows only one part (Home) when it loads, so the features are named here too. |
| `robots.txt`, `sitemap.xml` | `app/robots.ts`, `app/sitemap.ts`, built as plain files | Search engines find every language's page at once instead of guessing. |
| Shared-link picture | `fasolya.com/og.png`, 1200×630, made at build from the brand logo (`app/og.png/route.tsx`) | The 512px square logo was cut to a strip in the wide card of X, LinkedIn and Discover. |

The other apps: the staff app is never shown in search (`noindex` in `apps/staff/app/layout.tsx`); the customer app lets a
place's own page be found unless its owner turned it off, and names those places in `go.fasolya.com/sitemap.xml`
(docs/customer/[slug]/README.md, Search engines).

**Set up once by the owner, outside the repo:** in Google Search Console, add the domain `fasolya.com` (a TXT record at
Cloudflare proves it is ours; it covers `go.fasolya.com` too), then submit `https://fasolya.com/sitemap.xml` and `https://go.fasolya.com/sitemap.xml`. Bing
Webmaster Tools can import the same from Search Console. Why: without it Google finds the site only through links, often
weeks later, and nobody sees what it reads.

## Visitor counts (`app/analytics.ts`, owner 2026-12-12)

Google Analytics counts who opens fasolya.com: how many, from which country and device, in which language. Search Console
shows how people find the site in Google; Analytics shows what happens once they are on it.
- **Only the product website, only the live address:** the script in `<head>` (`root.tsx`) runs only on `fasolya.com`, so
  `localhost:3300` and Vercel previews count nothing. The staff and customer apps load nothing from Google. Why: every
  check while building the site would otherwise count as a visitor, and the apps hold business data.
- **No ads, no cookie where the law asks first:** Fasolya runs no ads, so Google may never use a visit for ads; visitors
  in the EU, Iceland, Liechtenstein, Norway, the UK and Switzerland are counted without a cookie (Google's consent mode), so
  the site needs no cookie banner. Example: a Kurdish owner in Germany opens `fasolya.com/ku/`; the visit is counted and
  nothing is kept on their phone.
- **The ID:** `GA_ID` in `analytics.ts`, from Google Analytics → Admin → Data streams → the fasolya.com stream
  (`G-3V0YCHK115`, set 2026-12-12). Empty, the page carries no script. It is public (every visitor's browser reads it), so it is in the code, not a
  secret.
- **Told to visitors:** the Privacy window says all of this (Privacy, below). A change here changes its words too.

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
| **Open restaurant.fasolya.com** / **Open go.fasolya.com** | Opens that app. The development copy `dev.fasolya.com` opens the apps' development copies instead (`restaurant.dev.fasolya.com`, `go.dev.fasolya.com`: `LINKS` in `restaurant.logic.ts`, from Vercel's Preview values). Why: a link on the dev copy that opened the live app would sign a tester up as a real restaurant. |
| Globe | Theme (Light, Dark, Automatic) and language, in a window (the shared `PreferencesBar`), kept in this browser. |
| **Download** | In the top bar, before Start free; on the phone, whose bar has no room, on Home after See the features. Opens the Download window (Download, below). Why there (owner, 2026-12-21): under Free on Price, nobody looking for the app found it. |
| **Shop computer app** | On The apps, in the restaurant's card, beside Open restaurant.fasolya.com: opens the same Download window (owner, 2026-12-21). Why: whoever reads what the restaurant app does sees there that it also comes for the shop's computer. |
| **Privacy** | Fine print on Home (under Start free; on the phone under the cards): opens the privacy window (Privacy, below). |
| `?` | The page's help, at the end of the top bar. |

## Download (a window, 2026-12-20)

Where an owner gets the shop computer's program (CLAUDE.md section 2, Installation and pairing). Before it, no page linked to
the installers: an owner had to be sent the Storage address by hand.
- **What it is for, first (owner, 2026-12-21):** three short bullets: print kitchen tickets, bills and receipts; keep working
  when the internet is down; and a business that stays on the cloud uses this same app to connect its printers. Why: people
  must know what they are about to download. Example: a cafe on the cloud thinks the app is only for offline work, and never
  connects its kitchen printer.
- **Its own address:** `fasolya.com/#download` (and `/en/#download`, …) opens it, as `#privacy` does; the staff app's
  login page and its Settings, General, Shop PC, link to it. `fasolya.com/` keeps the `#` part when it sends a visitor to their language's address.
- **What it shows then:** the newest version not withdrawn, one row per system with its size and its own Download (Windows 10 or
  11, `Fasolya-Setup-<v>.exe`; Linux on most computers, `_amd64.deb`; a Linux mini-PC, `_arm64.deb`), then what comes next:
  first a highlighted safety note (`download.needs.safety`, owner 2026-12-25) advising the owner to create an active staff
  account with no permissions to set up the PC and keep it with no permissions so stolen credentials cannot be misused (also
  in the install help warning), then the four steps (4 GB of memory and a 64 GB SSD; sign in on the page that opens; the
  owner approves the computer in Settings; to work offline, Switch to the shop PC outside opening hours once no open bills
  or waiting orders are left). macOS is not listed:
  its `.pkg` is not built yet.
- **Where it reads it:** `releases.json` in the public `releases` bucket of the cloud's Storage (`download.ts`), the list
  the release workflow writes (shop-pc/installer/README.md, Where a shop downloads the installer). The cloud is
  `NEXT_PUBLIC_SUPABASE_URL`, set when the site is built: the repo's `.env` locally; **on Vercel the owner sets it once on
  the `fasolya-website` project**, to the project that releases are published to (`FASOLYA_CLOUD_URL` of the release
  workflow). Why read when it opens, not when the site is built: a release
  does not rebuild the website, so a link written at build time would point to an old version, or to a withdrawn one.
- **The Android app for the shop's tablets** (owner, 2026-12-22), last in the window: "Android 8 or newer", what it is for (it works when
  the internet is down), Download, then three short lines like the computer's: it needs the shop computer app, and how to install it. Read from `android.json` in the same bucket
  (`shared/ui/android-app.ts`; docs/staff-android/README.md, which also says why not the Play Store); until one is published this part is not there.
  Why in this window: whoever sets up the shop's computer sets up its tablets next.
- **Only when opened:** a visitor who never taps Download reaches nobody but the website (the privacy window says so).
- **Its states, each with its own words (CLEAR ERRORS):** loading (the rows' shapes); `none`, nothing released yet or no
  cloud address in the build ("Not ready to download yet. Write to support@fasolya.com…"); `offline`, the list did not come
  in 15 seconds ("Could not reach the download list. Check your internet…"). A list that is not what the workflow writes
  (a version or file name that is not one) counts as `none`, never as a link.
- **Not checked here:** the list's signature. The shop PC checks its own updates, and Setup.exe is code-signed; the page
  only links to files in the bucket only the workflow writes.

## Privacy (a window, owner 2026-12-12)

What fasolya.com keeps and counts, in three short groups, one fact per line: **This website** (it asks for nothing, the
theme and language stay in the browser, its host Vercel sees the visitor's internet address to send the page, and Download
opens a list on Supabase, which sees it too); **Counting
visits** (Google Analytics: which page, which device, roughly where from; no ads; no cookie in the EU, the UK and
Switzerland; a cookie elsewhere, Visitor counts above); **Your choice** (Google's opt-out add-on, and support@fasolya.com).
- **Its own address:** `fasolya.com/#privacy` (and `/en/#privacy`, …) opens it at once, and the address follows the window
  as it opens and closes. Why: Google's Analytics terms ask the site to post what it counts, and a link must lead to it.
- **A window, not a page:** it reuses the shared `Modal` and the page's frame, so it is checked like every window (every
  size). Its two links are plain (`obvious`); the page's question "read about privacy" leads to it (HELP IS QUESTIONS).
- **Only what is true of the website:** the staff and customer apps are not described here. When this changes (a form, a
  new tool from another company), the window changes in the same change.

Logic: `useRestaurantPage()` (`restaurant.logic.ts`): the part, the group, the open feature and the windows, and the
Download window's list (`download.ts`, tested in `download.test.ts`); the features in their groups and the price are plain
data in `restaurant.content.ts`, which the server reads too (`site.ts`); no services (the website reads and writes nothing
but the public release list). Words: `i18n/` in en, ar, syr, ku. Help: `restaurant.help.ts`.

## Three layouts

- **Large screen:** the top bar (Fasolya and "For restaurants", the parts in a pill, globe, Download, Start free, `?`); each part fits
  the screen: Home's promise beside its two cards, the feature list beside the open feature, the two apps and the two
  prices side by side.
- **Tablet:** the same, with 48px targets; upright, Fasolya keeps only its logo and the parts only their words, and a part too narrow for its two columns
  (a container query) keeps the list beside a narrower feature, or stacks Home's cards under the promise.
- **Phone:** a slim row (Fasolya, globe, `?`), the part's large title and its line (on Home the promise's line, "Orders,
  kitchen, stock and exact profit…", never a second copy of the three facts under it: 2026-12-11), the part in one column, and the floating
  tab bar.
- **Scrolling (owner, 2026-12-13):** the one exception to FITS THE SCREEN: the whole page scrolls as one, like any website,
  the Fasolya header fixed at the top and the phone's tab bar at the bottom; a part opened from the tabs starts at its top.
  Why: a page whose middle part alone scrolled felt stuck and not smooth.

The browser tab's title follows the visitor's language ("Fasolya — Run your restaurant with one app"); the server's Arabic
title stays for Google and shared links. Why: an English page sat under an Arabic tab (2026-12-11).
