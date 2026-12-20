# Login (`apps/customer/app/login/`, go.fasolya.com/login)

**For:** signing up and logging in. Customers never have a password: Face ID or a fingerprint (a passkey, PASSKEY SIGN-UP
RULE), or their email and a code (EMAIL CODE LOGIN RULE).
**Who:** anyone; every business type.

Not drawn in the customer studio: it uses the staff app's login look (Fasolya's mark and name above one centred card,
the theme and language in a card under it), so both apps greet people the same way.

**What Fasolya is, before signing in (owner, 2026-12-12):** on the first step, under "Order from any place, from your
phone.", three short lines with their icons: find places near you; order at the table, to take away or to your door; split
the bill, send gifts and chat at the table. Why: a first visitor of go.fasolya.com (sent here when not signed in) saw only a
login and could not tell what the app is for. They slide away at the code and name steps, and step aside on a screen under
760px high (FITS THE SCREEN). Checked 2026-12-12 at 390×844, 375×667, 820×1180 and 1440×900, English and Arabic: no page
scroll, nothing cut. For search engines and shared links, go.fasolya.com's own description (Arabic, then English) is in
`app/layout.tsx`'s metadata; a place's page has its own ([slug].preview.ts).

| Step | What happens |
|---|---|
| **Use Face ID or fingerprint** (highlighted, first; one tap, owner 2026-12-12) | The finger, and the person is in; nothing is typed. When this browser made or used a passkey of ours (`fasolya:passkey` in its storage), or in the installed app (an iPhone keeps its storage apart from Safari's), the phone shows the passkeys it keeps for go.fasolya.com and the one chosen opens its account; that window closed (it showed none, or the person closed it), the same tap goes on to a new account, and closing that one too makes the browser forget, so the next tap goes straight to a new account (owner, 2026-12-12: a passkey deleted in the phone's password manager left people stuck on an empty window). Otherwise the same tap makes a new account: the `customer-signup` cloud function makes the login (at most 30 an hour from one network address, SIGNUP_LIMIT), the phone saves its passkey (its window says "Fasolya") and the name step comes, with no email (owner, 2026-12-12, 0291: a name and a nickname for every account). The phone's window closed: the login just made is removed at once, nothing is kept (owner: "do not save anything if they don't put their finger"). Shown only where the browser can use passkeys; elsewhere one line says to use the email (an app's built-in browser, an old phone). Why one tap: the phone's empty "Scan QR code" window made people stop. |
| Email → **Send me a code** | A 6-digit code is emailed; an email with no account gets one (sign-up = log-in). |
| Code → **Log in** | The sixth digit sends it by itself. If it was accepted but the answer was lost, the same code again logs in (2026-12-04). Why: a code works once, so a weak signal turned the right code into "wrong code". **Send the code again** after a minute; **Use another email**. |
| **Is my face or fingerprint safe?** (under the Face ID button; owner, 2026-12-20) | Opens a window (`passkey-about.tsx`, the same one Account opens): the face and finger never leave the phone, Fasolya never gets them, the phone makes a secret key for Fasolya that the face or finger only unlocks; with links to Apple's and Google's own pages that say so. Why: a customer asked for their face by an app worries it is kept. Example: Lana hesitates at Face ID; one tap shows her Apple's own page saying Face ID data does not leave the device. |
| Name (every new account, email or Face ID) → **Start** | `register_customer` through the cloud API: the name and the nickname, both required (NAME_REQUIRED, NICKNAME_REQUIRED; owner 2026-12-12, 0291). Under the name: it is private, staff see it only if the customer has a debt; under the nickname: what others see on gift wishes and in chat. An email account shows its email with **Use another email**; a Face ID one says "Signed in with Face ID", that email is optional and can be added later on Account, and **Have an account? Use your email** signs it out. On a short screen (under 700px high) both lines step aside (the help still says it). It cannot be skipped (PASSKEY SIGN-UP RULE point 3): whenever the page opens signed in without a name and a nickname (closed at this step, or an account made before 0291 with none), it comes back here, with what the account has filled in, and every page that needs an account sends the person here (`profileComplete`, gate.tsx). A Face ID login with no passkey and no account (closed before the finger) is removed and signed out (`dropPasskeySignUp`); one whose passkey was saved is kept and comes here. |

Then back to the page that sent the person here (`?next=`, only a page of this app, `login.next.ts`), or Places. The
address is read the way the browser reads it, not by its first letters (2026-12-03). Why: the browser drops a tab inside an
address, so a link with `?next=/<tab>/evil.example` passed the check and sent a person who had just logged in to a copy of
the login page on another site.
Logic: `useLogin()` (`login.logic.ts`) → `auth` (`shared/services/customer.ts`, `supabase/passkey.ts`). Errors: CODE_TOO_SOON,
EMAIL_LIMIT, SIGNUPS_CLOSED, INVALID_VALUE, WRONG_CODE, LOGIN_BLOCKED, NAME_REQUIRED, NICKNAME_LONG, NO_PERMISSION, OFFLINE,
TIMEOUT, and for Face ID PASSKEY_CANCELLED, PASSKEY_NOT_FOUND, PASSKEY_EXPIRED, PASSKEY_UNSUPPORTED, PASSKEY_UNAVAILABLE,
PASSKEY_FAILED, SIGNUP_LIMIT, SIGNUP_UNAVAILABLE — each its own message (CLEAR ERRORS), and every Face ID one points to the
email. Why: a phone whose Face ID fails must still have a way in. Example: Face ID sign-in is switched off on the project;
the page says "Face ID sign-in is off right now. Use your email." (PASSKEY_UNAVAILABLE). PASSKEY_NOT_FOUND (a passkey the
cloud no longer knows: removed, or its account deleted) also makes this browser forget it, so the next tap makes a new
account, as its message says.
