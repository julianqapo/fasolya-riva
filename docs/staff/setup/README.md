# Set up this shop PC (`apps/staff/app/setup/`)

What it is for: making a computer at the business its server (CLAUDE.md section 2, Installation and pairing). The shop PC
opens it by itself until it is ready: every page asked for before then is sent here (shop-pc/server/src/tablets/server.ts), and the
sign-in guard leaves it open (`auth-gate.paths.ts`), since nobody can log in on a PC that holds no business yet. Outside the
business-type groups: before the owner approves it, the PC does not know its business.
Why a page of the staff app and not one of the PC program: it is the same app the tablets open on the PC, with its themes,
languages and help, and the PC serves no second set of screens.

Who uses it: any active staff member (or the owner with their POS login), standing at the new PC.

## What it shows (one card, its stage cross-fading into the next)
- **Ask to use this PC:** the business's link name (kept on the device, as the login does), username and password. The hint
  above the form (and the setup help) advises using an active staff account with no permissions and keeping it with no
  permissions so stolen details cannot be misused (owner, 2026-12-25). The PC
  checks the login with the cloud's signing function and asks, as that person, to become the server (request_local_server),
  with the PC's own secret (sql/RULES.md: SHOP PC SECRET RULE).
  The password is never kept. Why one's own login: the owner sees who asked, and an outsider's laptop gets nothing.
  A PC of a business that works on the cloud shows this stage too while it is started without internet, with "no internet"
  under the form: it keeps no file about its business and the cloud tells it again as soon as it answers, with nothing to type.
  **The answer was lost** (the connection dropped just as the cloud saved the request): the form says the cloud can't be reached,
  and the PC asks the cloud at once, then every minute, where it stands; the page, read every 3 seconds here too, goes on by itself to
  "Waiting for the owner", or to "Approved" when the owner was quicker. Why: the PC once took "no answer" for "nobody asked".
  Example: the Wi-Fi dropped for two seconds as Sara asked, Riva approved the PC from home, and it showed the login form and
  refused Sara's every new try until someone restarted it.
- **Waiting for the owner:** who asked, for which business and when, and where the owner answers (Settings → General →
  Shop PC). The page reads the PC again every 3 seconds (every second while it copies).
- **Not approved:** the owner said no, or another PC asked after this one. **Ask again** starts over (it is still the same PC).
- **Approved:** the PC holds its cloud logins. While the business works on the cloud, the PC already serves: tablets open
  the app on its address and it passes every request on to the cloud, and it prints (cloud mode with a shop PC), so the
  page offers **Open the app**; to work without internet too, the owner taps **Switch to the shop PC** (outside opening
  hours, once no open bills or waiting orders are left, as the setup help notes).
  The PC hears that by itself at once (sql/RULES.md: SWITCH FROM CLOUD TO HYBRID). **Check now** asks the cloud this second
  instead (owner, 2026-12-02): switched, the page goes on to the copy; not yet, a line says "Checked: the owner has not
  switched to this PC yet"; no internet, it says so. Why: a message can be lost, and the person at the PC must not wait
  without a way to go on. Example: the owner switched while Riva's router was restarting; Riva taps Check now and the copy
  starts. Anyone at the page may tap it: it only asks, and the cloud decides. It is not shown on a PC that moved back to
  the cloud, which must start again first.
  A PC whose business moved back to the cloud shows this too (SYNC BARRIER, AFTER THE MOVE), with one line more, "To work
  without internet again, the owner starts again on this PC", and **Start again on this PC**: its own copy is old, the cloud
  has taken orders since. Asked to switch before that, it keeps printing and says so (LOCAL_NOT_EMPTY). While the Start
  again form is open, the lines and the networks step aside so the card fits.
- **Copying the business:** the shared bar (ProgressBar): the percentage, "1,240 of 3,000 records" and the time left
  ("About 3 min left", from how fast the count rose since the page opened; "Working out the time left…" before), rising
  every second (the page
  reads the PC every second while it copies): the cloud says first how many records the copy brings (download_rows,
  one table a call since 0329; total_rows, 0162, for an older program), and the PC counts each page it writes. Why: a bar that moved only between tables sat still for
  minutes on a business with thousands of bills, and the owner could not tell a slow copy from a stuck one. The cloud
  takes no orders meanwhile (SWITCH FROM CLOUD TO HYBRID). A business already in hybrid (a replaced PC) is copied at once.
  The old change history comes afterwards in the background, tried again by itself until it is done, and is not in the percentage.
- **Ready:** **Open the app** goes to the login on this PC. While photos still move (owner, 2026-12-01: the tables first,
  then the photos), a bar under it with the percentage, "138 of 300 photos copied" (or "sent to the cloud") and the time
  left; the page asks the PC again every 3 seconds.
- **The app's address** (Ready, and Approved while the business works on the cloud; owner, 2026-12-05): the address staff
  open on their tablets, beside a QR code that opens it, following the internet. While the PC's name can be found:
  `https://riva.local.fasolya.com`, "Staff open the app on their tablets here and install it". Once emergency mode opens
  (3 failed looks in a row, about 3 minutes into an outage): the PC's number on the Wi-Fi, `http://192.168.1.20`, with the
  announced `http://riva-fasolya.local` under it, "The internet is down: staff work on this PC here now". When the name works
  again it goes back to the https one. The switch slides (two Reveals), and the page reads the PC every 3 seconds.
  Under the https address, once the Android app is published: "Android tablet? Then tap Get the Android app." (owner, 2026-12-22), the
  button the tablet finds on the login page the code opens. Why a line and not a second code: beside each other nobody knows which one to scan.
  Why one address that follows the internet: the https name is the only one a tablet installs the app and gets push from,
  and it cannot be found without internet, when only the number reaches the PC; the number, not the `.local` name, since
  some older Android tablets do not understand `.local`. Example: a new waiter scanned the old code, which always opened the
  plain emergency page, and could not install the app. (Replaced 2026-12-05: a hybrid PC showed only its emergency address
  and its code, also on normal days.) A router that blocks public names pointing to local addresses keeps the PC in
  emergency mode, so it always shows the number, which is right there. Side by side, so the card fits every screen from a
  390×844 phone up with the photo bar too; on screens up to 720px tall Approved's two extra lines step aside for it, and a
  narrow phone breaks the link after its `//`, never inside a word.
- **Which network** (Ready and Approved, only when the PC has more than one network card; owner, 2026-12-02): "This PC has
  several networks. Choose the one the tablets are on", and a button per card (its name and address; the one that leads to
  the router marked "recommended", used until someone chooses). Chosen: one line, "Tablets reach this PC on Wi-Fi ·
  192.168.1.20", with **Change**. While the cards are open the app's address steps aside, and on Approved its last two
  lines slide away, so the card fits; on screens up to 800px tall the Ready (Approved) lines step aside for it too. Who may
  choose: anyone at the PC itself on this page (the installer opens it on localhost, where there is no PC login; another web page
  open on the PC is refused, OTHER_PAGE, also one that points its own name at the PC (DNS rebinding): the PC answers its setup
  calls only at its own names (also written with the dot a name may end with, `riva.local.fasolya.com.`, as the app takes it), and counts only localhost as "at the PC itself"; an ad must not pick the card), or the owner
  signed in on a tablet; a waiter gets "only the owner" and nothing changes; a tablet without a login sees **Log in to choose**
  in the cards' place. Why not a waiter: one tap on the laptop's virtual card points the shop's name at an address no
  tablet can reach, and the kitchen tickets stop. Why the card and not its address: the router may give the PC
  a new address any day, and the PC follows its card. Example: Riva's laptop listed its Linux tools' 172.20.48.1 first, and
  every tablet showed "server offline"; now the page asks, recommending Wi-Fi.
- **Switched off** (a newer PC was approved, or the owner went back to the cloud before the switch was done): the PC takes no more orders, and
  **Open the app** leads to the login: after it, the screen "Changes not sent to the cloud" lists what never reached the
  cloud, to enter on the cloud address (UNSENT CHANGES screen, apps/staff/app/shop-pc-unsent.tsx).
- **Start again on this PC** (TRYING HYBRID AGAIN), on a PC switched off, moved back to the cloud or refused as
  LOCAL_NOT_EMPTY: one tap opens it (it erases this PC); the owner's own username and password (anyone
  else: OWNER_ONLY); when changes never reached the cloud, "12 changes on this PC never reached the cloud. Starting again
  erases them: enter them on the cloud first", with **Show list** (the login, then the list) and **Start anyway**. Then
  the PC is emptied, asks again as a new PC, and shows "Waiting"; the owner approves it and switches to it on the cloud.
  A PC then asked for with another business's login and approved for it starts its program once more by itself: the page waits a few
  seconds and goes on (shop-pc/server/README.md, step 7).
  Why the owner's login: it erases what this PC holds. Why at the PC: a switched-off PC hears nothing from the cloud.
  The "Changes not sent to the cloud" screen never covers this page, and its **Start this PC again** leads here.
- **Business closed**: the PC takes no more orders; on this PC itself (`localhost`), **Sign out this PC** lets the owner
  wipe it without a password (since closed businesses refuse all logins).
- **Sign out this PC** (owner, 2026-12-25; on Approved, Ready, Switched off, Closed at localhost, or `LOCAL_NOT_EMPTY`):
  one tap opens it inline; the owner enters their username and password (verified locally in hybrid mode so it works offline;
  no password needed at localhost when the business is closed). In hybrid mode it warns to move back to the cloud in Settings
  first; if unsent changes exist, it shows how many (with **Show list** on a switched-off PC) and requires **Sign out anyway** (`UNSENT_CHANGES`
  until confirmed). Confirming stops every worker, wipes the local database, photos and TLS certificate, closes the HTTPS and
  emergency listeners, and returns the PC cleanly to **unpaired** (unlike Start again, it does not re-request pairing).
- What went wrong while the PC works on its own (no internet, a copy tried again) shows under the stage.

## Update now on a PC too old to copy the business (PC_OLDER; owner, 2026-12-03)
The copy stops and its progress bar goes away. The PC looks for the new version at once and the page says so. Once it is
downloaded, the page says "Version 1.4 is ready" with **Update now**: the PC starts it and goes on with the copy by itself, with no
login. Only on the PC itself, and only until it works (a tablet is told to tap it there); from then on Update now is the
owner's, in Settings. When the version cannot come (no internet, a full disk, files the antivirus holds, a package that is not the
listed one), the reason stands in place of "Looking for the new version", with the same words as in Settings. A version to go back to (withdrawn) is not offered here: it would be older still.
Why: nobody can log in on a PC that has not copied its business, and nothing installs by itself. Example: Riva sets up a new PC
with last month's Setup file and switches to it; the copy stops at a new column, the cloud waits frozen, and before, the new
version lay downloaded on that PC with nobody able to install it, so her restaurant could take no order.

## Every failure (CLEAR ERRORS)
WRONG_LOGIN, LOGIN_BLOCKED (with the minutes left), STAFF_INACTIVE, BUSINESS_CLOSED, LOGIN_UNAVAILABLE, FIELDS_REQUIRED;
INVALID_VALUE (the PC is already the server); ALREADY_PAIRED; SERVER_REPLACED; LOCAL_NOT_EMPTY (this PC's database holds
another business, or an older copy: the owner empties it with "Start again on this PC"; a copy cut off halfway is not this
error, it goes on where it stopped); CLOUD_UNREACHABLE (the page tries again by itself); CLOUD_LOGIN_REFUSED (its login ran
out; it asks for a new one every minute); CLOCK_WRONG (this PC's clock is more than 5 minutes off the cloud's: "Set the date and
time on it"; shown instead of CLOUD_UNREACHABLE, since a wrong date is what keeps the cloud from answering, and gone once the
clock is right); DISK_FULL (this PC's disk is full: delete files that are not needed; the copy goes on by itself, tried every 15 seconds);
PAYMENTS_IN_PROGRESS (a customer is still paying online: the cloud is not frozen for the copy until they finish, within 15
minutes; tried every 15 seconds; ONLINE PAYMENT GATEWAY RULE point 11, 0307); DATABASE_AWAY
(its database does not answer: tried again by itself); PC_OLDER (the cloud has a field or a table this PC's program does not; the copy saves nothing of that page; **Update now**,
below); NO_UPDATE (Update now, and that version is not ready any more: it downloads again by itself); UPDATE_DISK_FULL, UPDATE_NOT_SAVED,
UPDATE_BAD_PACKAGE, UPDATE_BAD_SIGNATURE, UPDATE_NOT_FOUND, UPDATE_POSTGRES_FAILED (why the new version does not come;
shop-pc/installer/README.md); OFFLINE (the PC's
program does not answer) and TIMEOUT with **Try again**. A PC that stops answering while the page shows a stage (an update
restarting it, a crash) is said under that stage at once, and the line goes with the next answer (owner, 2026-12-10). Why: with
the program stopped the page kept saying Ready, with its QR code. Not while the page itself restarts it (Start again, Update
now): their button's spinner says that. A stage the page does not read every few seconds is read again when it comes back to the
front (on-return.ts).
The status from another device needs a staff login of this PC (LOGIN_AGAIN), and so do **Check now** and **Ask again**, which answer
it (2026-12-05; before, anyone on the Wi-Fi read who asked for the PC through them, and could cancel the request); on this computer it stays open, so the
installer page works before anyone has logged in. The staff screens send that login with the poll. While a PC working on its own
database cannot reach that database (PostgreSQL restarting, or too busy to answer within 3 seconds), they answer DATABASE_AWAY ("wait
a few seconds"), or DATABASE_BUSY when it is only too busy ("try again in a moment"), never LOGIN_AGAIN, which signs the tablet out (only the database's own "not active" is LOGIN_AGAIN),
and the poll counts it as an answer, never "server offline" (2026-12-05; before, the owner was offered "Log in" for nothing, and the
tablets were sent to the emergency page, which cannot help then). The plain emergency
door, while it is open, still answers with no login: staff see whose PC it is before they log in again.
Choosing a network: LOGIN_AGAIN (a tablet with no staff login of this PC: "Log in on this PC first", with **Log in to choose**);
OWNER_ONLY (a waiter: "Only the owner can choose the network"); INVALID_VALUE (that card is gone, unplugged meanwhile: the list is read again);
CLOUD_UNREACHABLE (a business that works on the cloud, with no internet: the PC asks the cloud who the owner is. On the PC
itself the network can still be chosen).

## Layouts
As the login: one centred column, Fasolya's mark above the card and the appearance bar under it: 400px on a large screen,
520px on a tablet, the width of a phone (clear of the notch). The page never scrolls; the card scrolls inside itself as a last
resort, and the line under Fasolya steps aside on short screens. On a screen of 680px or less the mark also sits beside its name and the
asking form's first line steps aside. Why: on a 1366×600 laptop "no internet" was below the fold, exactly where a shop PC shows it.

## Files and services
`page.tsx`, `setup.logic.ts` (`useSetup`), `setup.sections.tsx`, the three views, `setup.module.css`, `setup.help.ts`, `i18n/`.
`useServices().db.shopPc` (`shared/services/shop-pc.ts`): `setupStatus` (with `network`: the cards, the chosen and
recommended one, the address in use, and whether to ask; and `signOut`), `ask`, `startOver`, `startAgain`, `signOutPc`,
`chooseNetwork`, answered by the PC itself at
`/setup/v1/` (shop-pc/server/src/start/lifecycle.ts). No database table is read by the page.
