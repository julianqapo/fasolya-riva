# Account (`apps/customer/app/account/`, go.fasolya.com/account)

**For:** the customer's own details and choices. **Who:** a signed-in customer.

Rows as in the studio, each opening its window (the shared `Modal`; a sheet on the phone). Designed for each screen
(owner, 2026-11-29):
- **Phone:** the profile row, then each group's title over its rows (48px), as Apple's settings; it fits a 390×844
  phone, and on a shorter one the rows scroll inside their own area while the page stays still.
- **Upright tablet (page 600–899px):** the profile across the top, Choices and For orders as cards side by side, Sign-in
  and Your data side by side under them.
- **Sideways tablet and computer (page 900px+):** the profile as its own card at the start (large picture, name, email,
  Change photo and Change name centred under them), Your data under it, Choices beside them, and For orders with Sign-in under it at the end, each with its
  title inside, lined up at the top. Why Sign-in at the end: under the profile it made the first column 106px taller than
  a 1366×600 screen; at the end the first and last columns are the same height.
Why: two columns of rows stretched across a 1920 screen left 900px between a label and its arrow, started at different
heights and looked unplanned; a third card under one column left a hole beside it.
- **Profile:** photo (Lana's illustration by default for everyone, the customer's own photo, or none: initials;
  CUSTOMER PHOTO RULE, `set_my_photo`), name (private: staff see it only for a debt), nickname (what others see on gift
  wishes and in chat). Every account has both from the login's name step, with Face ID too (PASSKEY SIGN-UP RULE point 3,
  0291); either can be changed but not emptied (NAME_REQUIRED, NICKNAME_REQUIRED). An account without them never reaches
  this page: it is sent to the name step first (gate.tsx). "Add your name" and "No nickname" stay only as the words for a
  missing value (NO BLANK VALUES).
- **Choices:** theme (Light, Dark, Automatic, saved on the account), language, Notifications on this device, install the
  app. Notifications (CLAUDE.md section 8; `customer-push.ts`, the shared push service, `save_push_subscription` for
  'customer'): an order ready or cancelled and a debt to confirm reach this phone even with the screen off; its line says
  what it does now (off, on, blocked in the browser, install first on iPhone and iPad, where the switch opens the install
  guide, or not available). While on, each sign-in saves the device for whoever signed in, in their language; Log out
  forgets it first. Why: a family phone must never show the last person's orders. Install the app opens the shared
  install window (one tap where the browser can, this browser's steps elsewhere) and is hidden once the app is installed.
  A "Confirm this debt" notification opens `/account?window=debts`: Account with the Debts window open (there is no
  debts page).
- **For orders:** phones, delivery addresses (city search; the form to add one is shared with the order's Phone and
  Address windows, `app/contact-parts.tsx` and `app/contact.logic.ts`, so both look and work the same; a delivery uses the
  ones the customer chooses for each order, never the first saved), debts to confirm or deny (DEBT CONFIRMATION RULE) and,
  for a confirmed one still owed at a place that takes payments online, Pay (0319, sql/RULES.md: ONLINE PAYMENT GATEWAY RULE
  point 12): its window (Back to Debts) takes all of it or a part, with the way chosen when the place has more than one, and
  "Pay with …" sends the customer to the provider's page (`payDebt`, the payment-gateway cloud function's `start_debt`); Back
  from it without paying finds Account working again (`shown-again.ts`, docs/customer/README.md, Back from a payment page). The
  page sends them back to `/account?window=debts&place=<business>&paid=<try>`; Account asks about the try once
  (`confirmOnline`, never trusting the way back), says paid, failed or still going through, and cleans the address. Why: a
  customer away from the place could not pay a debt. Example: Ahmed owes 25,000 IQD, taps Pay, chooses A part, types
  10,000, pays on ZainCash's page, and Debts shows 15,000 still owed. Chats
  (Open to chat on or off, `set_enable_chat`, the same switch as the table page's Chat tab, CUSTOMER CHAT RULE point 0: off, nobody at a restaurant sees you or can
  ask you, and requests waiting for you are declined; then the people you blocked, with unblock). Why the switch: a
  customer who wants a quiet evening keeps their nickname for gift wishes and is still left alone. Rows as designed: icons as tall as the words, small grey values and arrows,
  Theme with the sun icon, Delete my account and Log out in red, each with its icon (the door for Log out, as iOS's own Sign Out is red). The card at the top shows the name, "**Nickname: Lana** · others see it in chat and on gift wishes", as small as the email, the nickname in bold (owner, 2026-12-20: they must know it appears in chat before tapping anything), the email, and two buttons (owner,
  2026-12-20: "just make it change photo, change name, two buttons"): **Change photo** opens Your photo (the photo, Remove
  photo, Choose photo) and **Change name** opens Your name (name and nickname, Save, back to the page). Why: the name was
  hidden in a row inside the photo window, so nobody found it. Example: Lana wanted a new nickname and opened every row.
  **Choose photo** picks one from the device, then opens **Place your photo** (owner, 2026-12-13; Back to Your photo): the
  shared photo editor (`PhotoEditor`, the same as the staff Menu's Add photo): drag it into the square, zoom, turn, mirror,
  a look or light, contrast and colour, then **Save photo**, which draws the edit, makes it a small WebP and saves it as
  their own photo (CUSTOMER PHOTO RULE). Why: a selfie taken sideways or too far away showed as a tilted speck in the round
  picture. Example: Lana's photo came out on its side; she turns it once and moves her face into the square before saving.
- **Sign-in** (PASSKEY SIGN-UP RULE): **Face ID and fingerprint** opens the phones that sign in to this account (Supabase
  Auth's passkeys, never a column of ours), each with when it was added and last used, **Remove** on each, and **Add this
  phone** (hidden where the browser cannot make passkeys, or while Face ID sign-in is off on the project). One account
  may have several, e.g. Lana's iPhone (Face ID) and her Android phone (fingerprint). Under the list, **Is my face or
  fingerprint safe?** opens the same window as the login's (`passkey-about.tsx`, with Back to this one): Fasolya never gets
  a face or a fingerprint, with Apple's and Google's own pages (owner, 2026-12-20). Remove never takes the last way in:
  one passkey and no email is refused (LAST_SIGN_IN). Under it the account's email, or for an account made with Face ID
  **Add email**, with its reminder line ("So a code can open your account too, on any phone"): the email, then the
  6-digit code sent to it (Supabase's email change, then `set_my_customer_email`). An email another account uses is
  refused (EMAIL_TAKEN) and the accounts stay apart. Why the reminder: a Face ID account with no email is lost with its
  last phone.
- **Your data:** delete my account (cannot be undone: CUSTOMER ACCOUNT DELETION RULE), log out. Its window's Delete stays
  off until the customer types their account's email (any case, spaces ignored; an account made with Face ID and no
  email types the Delete button's own word, "Delete" or "احذف", since it has no email to type and perhaps no name) and ticks "I understand my account is
  deleted and this cannot be undone"; both clear each time the window opens (owner, 2026-12-08; `delete-confirm.ts`).
  Why: one tap on Delete erased the account. A screen check only: the email is on the profile card for anyone signed
  in, so the database checking it would protect nothing. Log out ends the
  login on this device only, also with no internet (2026-12-03). Why: without internet it did nothing, and the next person
  with the phone was still inside the account; with internet it also logged out the customer's tablet.

Every write goes through the cloud API; passkeys and the email code go to Supabase Auth itself, as the login does. Logic:
`useAccount()` → `profile`, `account`, `signIn` (`shared/services/customer.ts`).
