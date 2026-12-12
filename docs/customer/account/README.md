# Account (`apps/customer/app/account/`, go.fasolya.com/account)

**For:** the customer's own details and choices. **Who:** a signed-in customer.

Rows as in the studio, each opening its window (the shared `Modal`; a sheet on the phone). Designed for each screen
(owner, 2026-11-29):
- **Phone:** the profile row, then each group's title over its rows (48px), as Apple's settings; it fits a 390×844
  phone, and on a shorter one the rows scroll inside their own area while the page stays still.
- **Upright tablet (page 600–899px):** the profile across the top, Choices and For orders as cards side by side, Your
  data across the bottom.
- **Sideways tablet and computer (page 900px+):** the profile as its own card at the start (large picture, name, email,
  "Your photo"), Your data under it, and Choices and For orders as cards beside them, each with its title inside, lined
  up at the top.
Why: two columns of rows stretched across a 1920 screen left 900px between a label and its arrow, started at different
heights and looked unplanned; a third card under one column left a hole beside it.
- **Profile:** photo (Lana's illustration by default for everyone, the customer's own photo, or none: initials;
  CUSTOMER PHOTO RULE, `set_my_photo`), name, nickname (others at a table see it).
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
  ones the customer chooses for each order, never the first saved), debts to confirm or deny (DEBT CONFIRMATION RULE), Chats
  (Open to chat on or off, `set_enable_chat`, the same switch as the table page's Chat tab, CUSTOMER CHAT RULE point 0: off, nobody at a restaurant sees you or can
  ask you, and requests waiting for you are declined; then the people you blocked, with unblock). Why the switch: a
  customer who wants a quiet evening keeps their nickname for gift wishes and is still left alone. Rows as designed: icons as tall as the words, small grey values and arrows,
  Theme with the sun icon, Delete my account and Log out in red, each with its icon (the door for Log out, as iOS's own Sign Out is red). The card at the top opens Your photo as
  designed (the photo, Remove photo, Choose photo); its name row opens Your name (name and nickname, Back to the photo).
- **Your data:** delete my account (cannot be undone: CUSTOMER ACCOUNT DELETION RULE), log out. Its window's Delete stays
  off until the customer types their account's email (any case, spaces ignored) and ticks "I understand my account is
  deleted and this cannot be undone"; both clear each time the window opens (owner, 2026-12-08; `delete-confirm.ts`).
  Why: one tap on Delete erased the account. A screen check only: the email is on the profile card for anyone signed
  in, so the database checking it would protect nothing. Log out ends the
  login on this device only, also with no internet (2026-12-03). Why: without internet it did nothing, and the next person
  with the phone was still inside the account; with internet it also logged out the customer's tablet.

Every write goes through the cloud API. Logic: `useAccount()` → `profile`, `account` (`shared/services/customer.ts`).
