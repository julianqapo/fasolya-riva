# Settings (`apps/staff/app/(shared)/settings/`)

What it is for: the business's General settings (location, your link and search listing, the owner's POS login, the shop
PC and updates, closing the business), Preferences (theme, language, notifications), Currencies (currencies taken and
their exchange rates), and Payments (the business's own ZainCash, FastPay or Qi Card accounts). Saved order notes moved
to the Menu page. Every business type uses it; owner only (the database refuses others).

- Data: `shared/services/settings.ts` (`page`: list_currencies, sorted, counted and paged by the database, TABLE READ RULE;
  `addCurrency`, `updateCurrency`, `deleteCurrency`, `setRate`,
  `closeBusiness`): reads `currency`, `exchange_rate`; writes only through add_currency, update_currency, delete_currency,
  set_exchange_rate, close_business.

## What the owner sees and does
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **Top bar:** four tabs (owner, 2026-12-13; Apple's segmented switch): **General / Preferences / Currencies / Payments**,
  with **+ Currency** at its end on Currencies (the phone: the switch under the large title, the add button in the action bar
  at the bottom, owner, 2026-12-06). General opens first. Why tabs: one page with all of it would scroll; each part fits the
  screen. (Replaced 2026-12-13: Currencies / Business / Notes; the saved notes moved to the Menu page, Payments got its own
  tab, and the theme, language and notifications are also under Preferences.)
- **Preferences** (owner, 2026-12-13): the person's own theme (Light, Dark, Automatic) and language and "Notifications on
  this device", the same shared parts as in the user card's window (AppearanceCard, PushSwitch), in one card. They are the
  person's own, so they work on a view-only screen too.
- **Currencies:** the shared Table (Currency, Symbol, Rate read the natural way: "1 USD = 1,310 IQD", "—" for the base currency, which has
  no rate; Base or Off at the end: owner, 2026-12-07, "Base" was written twice in one row; on the tablet and phone the base's
  line says "All totals are in IQD"), sorted by the heading tapped, 50 at a time; "2 of 2 currencies" under it. A switched-off one is faded.
- **The currency picked** (the detail column; the first until one is tapped): Base currency, Taken at the counter or
  Switched off; its symbol and rate; **Taken at the counter** as a switch saved the moment it is turned (the
  base always stays on; it turns off only once no cash, tips or supplier debt is left in that currency:
  CURRENCY_HAS_MONEY, CURRENCY OFF RULE, 0250. Why: cash out, tips and invoice payments take only a currency still taken,
  so $200 left in dollars turned off could not be taken out of the drawer); **Remove**, **Set rate**, **Edit**.
- **Windows** (ADD AND CHANGE IN A WINDOW): a currency (code and symbol; the code stays once money uses it:
  CURRENCY_LOCKED. No decimal places: an amount is typed as it is said, 1.5 is 1.5, MONEY IS A NUMBER RULE. Why: the owner
  had to choose "decimals" without knowing what it meant, and a wrong choice broke every amount of that currency), remove (a warning; a currency money uses cannot be removed: CURRENCY_IN_USE), its
  rate (which way round you say it, then the number: the database keeps it with 15 decimals, RATE PRECISION RULE), closing
  (a warning, and typing a word to confirm; it takes the owner's email login at any time, never the POS login:
  EMAIL_LOGIN_NEEDED, OWNER REAUTH RULE, 0313). The studio's closing window asks for an email password, but owners have none
  (EMAIL CODE LOGIN RULE), so only the word stays. (Replaced 2026-12-13: a line saying the owner must have signed in within
  the last 10 minutes; the owner dropped that limit, "Drop it too". Example: Riva, signed in since 9 am, was sent to sign in
  again before she could approve her new shop PC at 6 pm.)

- **Your email login** (owner, 2026-12-20): a card with the email the owner logs in with (`business.email`), read only,
  shown to the owner only (`session.isOwner`), whichever login they used: the email code or their POS username. Read with
  the rest of the business (`SettingsDb.business()`, `ownerEmail`). Why: an owner who works all day with the POS username
  forgets which email they signed up with, and it is the only way to the things that need the email login (a new shop PC,
  closing the business). Example: Riva signed up with an old Gmail, logs in on the shop PC with "riva" for months, and
  cannot tell which inbox gets her code. A shop PC shows the email the business had when the PC copied it.

- **Your link** (owner, 2026-12-06): a card with the business's link name, which staff type at sign-in on
  `<type>.fasolya.com`, and the link customers open (`go.fasolya.com/<link>`, on its own line under its label), with
  **Copy link**. Read from the login (`session.business.slug`), so it never needs loading. Why: once signed in, nothing
  showed the link name. Example: the owner adds a waiter and cannot tell her what to type in "Business link name".
  Copy needs a padlock page; on the shop PC's emergency page it says to write the link down instead.
  Under the link, **Show in Google and other search engines** (owner only, owner 2026-12-12; sql/RULES.md: SEARCH LISTING
  RULE): one switch, on until the owner turns it off (0294: never chosen = shown), saved at once (set_search_listing) and read again, so a refused tap
  never looks on. On: the place's page is in go.fasolya.com's sitemap and may be shown in search; off: search engines are
  told to leave it out, while the link still works. It lives on the cloud, so it stays on in hybrid view-only mode and is
  not drawn on the shop PC's address (the shop PC cannot read it). Why on by default (owner, 2026-12-12; replaced the same
  day: off until turned on): a new place is found in Google from its first day; a place that takes orders only from its
  regulars turns it off. Example: Riva signs up, and "Riva Erbil" in Google finds go.fasolya.com/riva.
- **General:** where the business is, the owner's POS login, the link, the shop PC, each changed in its window (ADD AND CHANGE IN A WINDOW), then **Close the business**
  set apart in red ("Everything is kept; no one can sell any more"; moved here from under the currencies). Its window's
  **Close it for good** stays faded until the word is typed (owner, 2026-12-07: lit before, it looked like one tap closes):
  - Where the business is (BUSINESS DIRECTORY RULE): city, street, building, directions, map point set or not; until it is
    set, the card says customers searching near the business cannot find it. The window: the city searched by name in any
    language from the fixed city list (CITY LIST RULE), street, building, directions, and **Use my current location** (the
    device's point, asked of the browser; refused or failed says so: GPS_DENIED, GPS_FAILED). set_business_location: the
    owner only, on the cloud; a point more than 50 km from the city is refused (LOCATION_TOO_FAR).
  - **Online payments** (owner only, on the cloud; owner 2026-12-13; sql/RULES.md: ONLINE PAYMENT GATEWAY RULE): the
    business's own ZainCash, FastPay and Qi Card accounts (0299: one, two or all three; customers choose among those switched
    on), so customers pay its bills straight from their phone into them; Fasolya never holds the money. Every provider has
    its own card on the Payments tab, the ones set up first, then the rest, each group in the order ZainCash, FastPay, Qi Card
    (owner, 2026-12-13: "it should list all the providers on the page … list the one that has been setup at the beginning";
    replaced: one card with **Add another** and a provider switch inside the window. Why: the owner saw at once which are set
    and which are not, without opening anything). A card that is set up and moves glides to its new place. Not set up: "Not
    set up", what to ask that provider for, and **Set up**. Set up: its server (Test or Live), its ids under their labels
    (ZainCash's client id, FastPay's store id, Qi Card's terminal id and username), the secret's last 4 characters only, the
    provider's last answer with its time, the switch **Customers can pay with …** (faded until the provider accepted the
    logins), **Test connection** (asks that provider again; a refusal switches paying with it off) and **Change**. Set up and
    Change open the same window, on that provider only (owner, 2026-12-13: "simple, step one two three"): three numbered steps
    (apply, with **Apply** opening the provider's own page; what it sends you; enter them and tap Check and save), Test or
    Live (only on the development project and the developer's computer, `testPayments`; on production every account is
    live and the choice is not shown, owner 2026-12-13: a test account there took a provider's published test card as money),
    the provider's own fields and its secret or password (typed only to set or change it; Arabic digits typed in an id become
    0-9, since Qi Card's terminal and username take plain characters only, 0315), a line on what Test or Live
    means for that provider, and **Check and save**: the payment-gateway cloud function asks the provider with them and saves
    only if it accepts (GATEWAY_REFUSED saves nothing; GATEWAY_UNREACHABLE; GATEWAY_LIVE_UNAVAILABLE until ZainCash's or Qi
    Card's live address is set; TEST_PAYMENTS_OFF for a test account on production; PAY_FIELDS_REQUIRED when a field is not
    as the provider gives it). Another account, or Test to Live, is saved at any time, even while a customer is paying:
    each customer's payment keeps the account it is paid into and is checked with it (0370; replaced: refused for an hour
    with PAYMENTS_IN_PROGRESS, 0359). Why: Sara's 30,000 paid at 20:25 into Riva's old FastPay store was looked for in the
    new one after Riva saved it at 21:40, and never reached table 4's bill.
    What changes inside the
    window (Test or Live, an error) glides; nothing jumps (owner, 2026-12-13). Saving and Test connection take the owner's
    email login at any time (0310; replaced: one made in the last 10 minutes, REAUTH_NEEDED); the owner's POS login is refused
    (EMAIL_LOGIN_NEEDED). Why: Riva, signed in since the morning, was told to sign in again to save Qi Card. It stays on in
    hybrid view-only mode and is not drawn on the shop PC's address. Example: Riva sets up ZainCash and FastPay; Sara at table
    4 picks FastPay in Pay online.
  - Username and password login (the owner's POS login): the owner's own username and password to log in without their
    email (set_owner_pos_login), needed to log in on the shop PC, which allows only a username and password (LOCAL LOGIN
    RULE); a first login needs a password. Under the password, the shared `PasswordRules` ticks each part of the STAFF
    PASSWORD RULE as it is typed. Changing it, the field says only "New password" and a line under the rules says that an
    empty one keeps the old one (owner, 2026-12-07: "(empty keeps it)" in the label spilled out of the field). Why the name: "POS login" told an owner nothing; this says what it is and why.
    (Replaced 2026-11-30: "Your POS login".)
    On the cloud address of a business working on its shop PC (view only), the button is **New password** instead: its
    window takes only a new password (with the same checklist), from the owner's email login; the shop PC takes it within a
    minute while it has internet, and every device logged in as the owner there must log in again (request_owner_pos_password,
    OWNER PASSWORD FROM THE CLOUD RULE). Until the PC has it, the card says "New one waiting for the shop PC". Why: the
    shop PC takes only that password and the cloud copy is read only, so an owner who forgot it could get in nowhere.
    Example: Riva forgets it at home on Friday night, sets a new one from her phone, and logs in at the shop the next
    morning. The username is changed on the shop PC itself.
  - **Shop PC** (SERVER APPROVAL RULE; `db.shopPc`, `get_local_server_status`): the business's PC and since when, the PC
    waiting ("Ali asked 30 Nov, 09:10", or "You asked"), and what the business works on (the cloud, the shop PC, or
    switching). With no PC yet, a line says how to get one: install Fasolya on a shop PC, and for safety create an active
    staff account with no permissions (kept with no permissions, owner 2026-12-25) to pair it, then approve it here (owner, 2026-12-07: "None yet" alone left the owner stuck). **Download the app** opens fasolya.com's
    Download window in the app's language (`downloadPage`; owner, 2026-12-21). Why: the line said "install" but not
    where from. It stays when a PC is already there (a dead one is replaced by installing on another), steps aside while a PC
    waits for approval, and works on a hybrid business's view-only cloud address. The development copy opens `dev.fasolya.com`
    (`NEXT_PUBLIC_WEBSITE_URL`, Vercel's Preview value of `fasolya-staff`). **Reject** answers at once (reject_local_server: it switches nothing off). **Approve** opens its window: whose
    PC becomes the server, and a red warning when an older PC is switched off for good (what it has not sent is lost, except
    a customer's online payment it took: the new PC is given it again and puts it on its bill, or Corrections lists it, 0375); the
    owner's email login approves it, never the POS login (approve_local_server, exactly the PC shown: SERVER_NOT_PENDING when another asked since, SERVER_ELSEWHERE
    when that PC is already another business's server).
    Both stay open on a hybrid business's cloud address, which is otherwise view only: a dead PC is replaced from there.
    Once a PC is approved and the business is in cloud mode, **Disconnect** (owner, 2026-12-25) opens a red confirmation window
    (`disconnect_local_server`, owner's email login, 0409): it removes the PC from the business and cuts off its printing and
    tablet relay immediately, while reminding the owner to tap **Sign out this PC** on the PC's setup page to erase its local
    files too. Beside it, **Switch to the shop PC** opens its window: the cloud stops taking
    orders while the PC copies the business, warns not to switch while operating and to finish all open bills and waiting
    orders first (outside opening hours), then staff work on the PC's address (request_mode_switch); off until the owner's
    POS login is set (the page's help step 4 says the same). Example: Ali sets up the new mini-PC at 09:10; Riva, at home, sees "Ali asked 09:10", approves, then
    switches outside opening hours; ten minutes later the restaurant works on the PC even with the internet down. On the shop PC's own address the
    card says to do this on the cloud address (CLOUD_ONLY).
    While that switch is still going on, **Go back to the cloud** opens its window (red): the switch stops and the cloud takes
    orders again at once; what was ordered on the PC since then is lost and entered again here, and the PC must be approved
    again for another try (go_back_to_cloud, the owner's email login; GO BACK TO CLOUD). It stays open on the view-only cloud
    address, and the page is no longer view only right after. Pressed once the switch is over: SWITCH_FINISHED; the cloud busy
    for a moment: SWITCH_BUSY. Why: until the copy is done nobody can take an order anywhere. Example: the new PC's disk breaks
    at 40% at 11:00; Riva goes back to the cloud, and lunch is served.
    During either move, from the request until it ends or is cancelled, customers cannot start paying online ("pay the
    cashier", PAYMENTS_PAUSED), and the move waits for a payment already started, at most 15 minutes (ONLINE PAYMENT GATEWAY
    RULE point 11, 0307). Why: a payment finishing in the middle of a move reached no bill. Example: Sara is on ZainCash's page
    when Riva taps Move back to the cloud; her 18,000 lands on table 4's bill first, then the shop locks.
    On a business working on its shop PC, **Move back to the cloud** opens its window (red: from then
    on the shop needs the internet to take orders): the PC sends every change still waiting, then the cloud takes over;
    a warning instructs not to move while operating and to finish all open bills and waiting orders first, outside opening
    hours (the page's help shows the same warning);
    then staff log in again at the same address and the PC keeps printing (request_mode_switch('cloud'), the owner's email
    login; SYNC BARRIER, AFTER THE MOVE). It stays open
    on the view-only cloud address: the owner can ask only there. Example: Riva stops using her shop PC at 23:00; her last
    40 changes are sent, and at 23:03 the cloud takes over with not one bill lost: nothing is counted first, since an empty
    queue means the cloud has everything (owner, 2026-12-19). A move refused before that day, when the copies were still
    counted, shows in red (SWITCH_REFUSED: "contact support"); the button comes back to ask again. The PC locks the shop only when its changes can really go: while the
    oldest one waiting was refused by the cloud (no paid time left, or a change it refuses), the restaurant keeps working and
    the move waits (sync_barrier_lock, REFUSED, 0284). Why: the lock then timed out every hour, forever. Example: Riva's paid
    time ended on 1 December with 40 changes waiting; every hour no waiter could send an order for 5 minutes.
    While the move is asked and not finished (refused too), **Cancel the move** answers at once (cancel_move_to_cloud, 0285,
    any owner login: it switches nothing off; no window: asking again undoes it): the business stays on its shop PC, which
    stops the move within 30 seconds, and orders paused for it start again within 5 minutes. It stays open on the view-only
    cloud address. Pressed once the move is over: SWITCH_FINISHED. Why: a move that could not finish stayed asked for good,
    and the card said "Moving back to the cloud". Example: Riva decides to keep her
    shop PC after all; she cancels, and the card shows "The shop PC" again.
    The card follows the shop PC by itself, with no reload (every 3 seconds while it switches, copies or moves, every 30
    while the business works on it), from what the PC reports (report_local_server, 0164): during the copy a bar with
    "46%", "1,380 of 3,000 records" and the time left ("About 3 min left", worked out from how fast the count rises: the
    shared ProgressBar), the same as the PC's own setup page; during the move back the same bar with "30 of 80 changes
    sent" (owner, 2026-12-01: the progress and the time left on both sides); then, while the photos follow the tables,
    the same bar with "138 of 300 photos copied" (IMAGE SYNC RULE: the business already works); afterwards "Waiting to send" (its changes not yet on the
    cloud) and "Last change received". A red line opens when something is wrong, decided on the database's clock:
    OUT_OF_TOUCH (the PC has not reached the cloud for 30 minutes: "not backed up since 21:10, check its internet") or STUCK
    (changes wait and none has arrived for 30 minutes: "check the shop PC's screen"). Why: before, the owner saw only
    "Switching…" and could not tell when it was done, nor that the shop's internet had been down since yesterday and the
    cloud copy was a day old.
  - **This shop PC** (on the shop PC's own address, in place of the card above, which answers CLOUD_ONLY there;
    `db.shopPc.pcVersion`, `updateNow`; the PC's `GET /setup/v1/updates` and `POST /setup/v1/update-now`, built 2026-12-01):
    this PC's version and what comes next: "Up to date", "Downloading version 1.3.0", "Version 1.3.0 is downloaded:
    install it at a quiet moment", or "This version has a problem: go back to 1.1.0" (a withdrawn version). A problem shows as a red line with its own words (the internet, also when it cut a download off halfway, a list
    not signed by Fasolya, a package that is not the one listed, a version not found, a full disk: UPDATE_DISK_FULL,
    files the PC could not save, often because of an antivirus: UPDATE_NOT_SAVED, the database's last fix that did not
    install: UPDATE_POSTGRES_FAILED, shop-pc/installer/README.md). With a version ready, **Update
    now** (the owner) opens its window: the new version starts, and the tablets show "server
    offline" for a few seconds. Nothing installs without it, at any hour (owner, 2026-12-03; CLAUDE.md section 2, When the shop
    PC installs): the owner is told by a line on every screen of the shop PC's address (`apps/staff/app/update-notice.tsx`). The window closes on "Updating: the shop PC is starting the
    new version" (for a business that works on the cloud the PC first asks the cloud who the owner is, so without internet it
    says "The cloud can't be reached"); the PC answers before it stops, so the owner never sees "no connection" for an update that is starting.
- **Payments** (owner, 2026-12-13): one card per provider on its own tab (Online payments, above); on the shop PC's address,
  one line that payments are set on the cloud address.

## Each device
Large screen: four tabs (General, Preferences, Currencies, Payments); Currencies shows the table and its legend beside
the currency picked (340px column), while General holds location, your link, owner POS login, Shop PC, and closing the
business. Tablet: Currencies as one list with its sort picker. Phone: Currencies as the list, then the currency with
Back, and General / Preferences / Payments as single-column cards.
Measured with no page scroll at 390×844, 820×1180 and 1180×820, across every tab.

## Answers
INVALID_VALUE, NOT_FOUND, CURRENCY_LOCKED, BASE_CURRENCY_DELETE, CURRENCY_IN_USE, CURRENCY_HAS_MONEY, EMAIL_LOGIN_NEEDED, LOGIN_AGAIN, and the
page's own RATE_REQUIRED, CODE_REQUIRED, CONFIRM_REQUIRED; for General and Payments LOCATION_TOO_FAR, BUSINESS_CLOSED,
WEAK_PASSWORD, USERNAME_TAKEN, SERVER_NOT_PENDING, SERVER_ELSEWHERE, CLOUD_ONLY and the page's own CITY_REQUIRED, STREET_REQUIRED, NAME_REQUIRED, PASSWORD_REQUIRED,
GPS_DENIED, GPS_FAILED; plus the shared ones; anything else UNKNOWN.

**2026-12-01:** the rate line ("1 USD = 1.39 CAD") and a currency's symbol ("CA$") are isolated, so they keep their order
inside Arabic, Syriac and Kurdish text. Why: unisolated they read "USD = 1.39 CAD 1" and "$CA".
