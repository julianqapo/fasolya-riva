# The Android staff app (`apps/staff-android/`)

**What it is (owner, 2026-12-22):** an Android app that shows the staff app the shop PC itself serves, at its normal secure address
(`https://<slug>.local.fasolya.com`), and reaches it also when the internet is down. For a shop with a shop PC, on Android tablets and
phones. Downloaded from inside the staff app and from fasolya.com's Download window, not from the Play Store (the owner's choice).

**Why:** in an outage a browser cannot turn the PC's name into an address, so staff go to the emergency page, which is not
encrypted. Example: a customer who knows Riva's Wi-Fi password makes the name fail, the waiter logs in on the emergency page, and
his password is read off the air. In this app that page never opens: the connection is encrypted up to the shop PC, always.

It holds no screen of the staff app: an update of the shop PC is an update of what it shows. So it changes rarely.
Taking it away: delete `apps/staff-android/`, `.github/workflows/android.yml`, `scripts/release/publish-android.ts`,
`scripts/android-app.test.ts` and `shared/ui/android-app.ts`; the staff app then offers only the web app, as before.

## Which app for whom
| | Android app | Web app (installed from the browser) |
|---|---|---|
| Best for | the shop's tablets | a person's own phone |
| Internet down | goes on in the same page, encrypted, nobody logs in again | the emergency page |
| Rings with the screen off | yes, on the shop's Wi-Fi, also with no internet (Alerts, below) | yes, anywhere there is internet |
| iPhone, iPad, computer | no | yes |

The staff app says the same in its install window, one card each (docs/shared/ui/components.md: `InstallGuide`). The shop PC's setup page names it
under its QR code, which opens the login page with **Get the Android app** (docs/staff/setup/README.md).

## How it reaches the shop PC without internet
| File (`app/src/main/java/com/fasolya/staff/`) | What it does |
|---|---|
| `LinkName` | the shop's link name in what a person wrote or pasted |
| `ShopFinder` | asks for the PC's address in several ways at once (the last one that worked, the public record, the PC's announced name) and believes none: only the machine that proves it holds the certificate for that name is used |
| `MdnsName` | asks the Wi-Fi itself for `<slug>-fasolya.local`, which the PC announces (shop-pc/server/src/network/emergency.ts) |
| `ShopNetwork` | keeps the connection on the shop's Wi-Fi or cable, although it "has no internet" and the phone has mobile data |
| `ShopProxy` | the app's own door on the device (127.0.0.1): Android's web window reaches the shop's name through it, and it leads nowhere else. It passes encrypted bytes on and can read nothing |
| `MainActivity` | the window: the page, the camera for scanning, choosing a photo, saving a QR code, printing, a phone number tapped, the bars' colour |

Nothing on the shop PC changes for it: the certificate it has is the proof (CLAUDE.md section 2, Local address and HTTPS).
A certificate lasts 90 days and renews at 30, so an outage under about a month changes nothing; after that the app refuses it, as a browser would.

## Alerts: it rings with the screen off (owner, 2026-12-22: "option one")
The app stays connected to the shop PC by itself, so nothing goes through Google or our cloud. Turned on with the staff app's own switch,
**Notifications on this device** (the user card, and Settings): Android asks to allow notifications, then once to let the app work with the
screen off ("Allow"). While it is on, Android wants a small permanent notice: "Rings for new orders", or "Looking for the shop PC…".
- **What rings:** a new online order waiting for an answer, and an app order the kitchen finished; the same words as a push
  (`cloud/functions/push-sender/message.ts`). Tapped, it opens Online orders. Answered on another tablet, it goes away here.
- **For whom:** whoever is signed in on the device and may answer app orders (`online_orders`); the switch refuses anyone else. Signed out,
  it stops; the next person who signs in gets theirs. The login over (12 hours, or switched off): a silent "Log in again to hear new orders".
- **Never twice, never lost:** what it saw is kept on the device; after the Wi-Fi was away, or Android ended the app, it asks what waits now. It goes
  on by itself after the tablet restarts and after an update of the app.
- **Blocked** (someone said no in Android): the switch shows **Open settings**, straight to this app's notification settings; allowed there, it is
  on at once. A web page cannot open a device's settings, so in a browser the switch still says where to look.
- **The sound** is the device's own; it is changed in Android's settings of the app, row "New orders".

| File | What it does |
|---|---|
| `LiveLine` | the live connection, in the words of `shop-pc/server/src/tablets/live.ts`; it hears only that a table changed |
| `OrderWatch` | decides what rings: asks the shop PC, as that person, what waits and what is ready; connects again by itself. The ready ones are read to the end of the list, 50 at a time (2026-12-23). Why: by the first 50 alone, on an evening with 60 app orders on their way, a finished one further down never rang. Each next 50 begin with the last row already read; when that row is another one now, the list moved between the two reads and that look takes no notice away (2026-12-23). Why: an order handed over in that moment moved every row up one place, the 51st was read by neither page, and its notice went although it still waited |
| `AlertService` | keeps it going with the screen off, and shows and rings (Android's "connected device" kind of work) |
| `AlertStarter` | goes on after a restart or an update |
| `AlertWords`, `Json` | the words in four languages; reading the shop PC's answers |

**Its limits:** the device must be on the shop's Wi-Fi. A waiting order comes through the cloud, so with no internet at the shop there is none to
hear; a ready one still rings. A customer who denied a debt is told by push only (the web app), not here: the shop PC does not hear of it. An
owner signed in by email (a business on the cloud) is asked to log in with a username and password. It uses some battery; a tablet on its
charger notices nothing. Some makers' tablets end such apps anyway: try it on the shop's own.

## The first screen (`assets/start/`)
Asked once: which shop is this device for (its link name). Then it says, in English, Arabic, Kurdish or Syriac: looking, not found,
"This is not the shop's PC" (something else answered: also when the device's date is wrong), cannot be reached (asked again every 5
seconds, with "Another shop"), or that Android System WebView is too old. Inside the staff app, "The shop PC cannot be reached" has
"Another shop" too, and never the emergency link (`apps/staff/app/shop-pc-emergency.tsx`).

## What it may do
INTERNET, the network's state, hearing announced names, and the camera (asked only when someone scans). For the alerts: notifications (asked when
someone turns them on), working with the screen off, starting after a restart, and asking once not to be put to sleep. Plain http is refused by Android
itself (`network_security_config.xml`). Android 8 or newer. It is built for Android 16 (`targetSdk 36`): from 37 on, Android asks each
person to allow the local network (`ACCESS_LOCAL_NETWORK`), so raising it needs that question added first.

## Trying it, and publishing it (`.github/workflows/android.yml`)
- **To try:** every push to `dev` that changes it runs its tests and builds it; the file `fasolya-android-try` is on that run's page on
  GitHub (Actions → Android app). Remove an older try from the tablet first: each has a key of its own.
- **To publish:** GitHub → Actions → Android app → Run workflow, with a version higher than the last (`1.0.0`), then approve. The staff
  app offers it from then on; a tablet with an older one gets "New version of the Android app". Nothing installs by itself: outside
  the Play Store, Android always asks the person.
  Versions are compared as numbers (2026-12-23). Why: typed with a zero, `1.01.6`, the app on `1.1.5` saw "01" and "1" as different
  words and never offered it. Inside the app the install window shows that newer app with Download: Android's web window names itself
  like WhatsApp's built-in browser, and was first told "open this page in your phone's browser" (`installCase`, shared/ui/install.ts).
- **On the tablet:** Install app → Android app → Download, open the file, allow the browser to install apps when Android asks (once).

### The key (once, before the first publishing)
Android takes an update only when it is signed with the same key, so make one and never lose it. Losing it: every tablet must remove
the app and install it again. In a terminal on the Mac (nothing to install), outside the repo:
```
openssl req -x509 -newkey rsa:4096 -sha256 -days 10000 -subj "/CN=Fasolya" -keyout key.pem -out cert.pem
openssl pkcs12 -export -inkey key.pem -in cert.pem -name fasolya -out fasolya-android.p12
base64 -i fasolya-android.p12 | pbcopy
```
On GitHub → Settings → Environments → `release`: the secret `ANDROID_KEYSTORE_BASE64` (what was copied) and `ANDROID_KEYSTORE_PASSWORD` (the
export password). Keep `fasolya-android.p12` and its password in a password manager, then delete `key.pem`. It is never in the repo.

**Google's check of who makes an app:** from 2027 Android will refuse, on most devices, apps whose maker is not registered with
Google, also outside the Play Store. Fasolya registers in the Android Developer Console, with this app's name (`com.fasolya.staff`) and key.

## Tests
- Java (`app/src/test/`), in the workflow: real encrypted servers for the PC, one that pretends, one that moved, one that is off, an outage,
  many requests at once, and garbage at the door and on the Wi-Fi. The alerts (`OrderWatchTest`): one ring per order, none after a restart of the app,
  what came while the connection was away, a PC that goes silent, another network, the login's end, no permission, garbage, and that the login is
  never sent to another machine. Tried by hand against the shop PC's real `live.ts` (2026-12-22): two quiet minutes, an order, a ready one, a person switched off.
- `scripts/android-app.test.ts` and `shared/ui/android-app.test.ts`, `apps/staff/app/android-app.test.ts`, on every commit: the names, messages, colours and words both sides share.
- **Not done yet:** built and run on a real device. First with the internet off: a tablet, and a phone with mobile data on; then the camera,
  saving a menu QR code, printing the unsent changes, Light and Dark, and turning the tablet. The alerts: screen off for an hour with and without the
  charger, after a restart, notifications refused and allowed again with Open settings, and the login's end.
