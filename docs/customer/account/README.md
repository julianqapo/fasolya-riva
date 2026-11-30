# Account (`apps/customer/app/account/`, go.fasolya.com/account)

**For:** the customer's own details and choices. **Who:** a signed-in customer.

Rows as in the studio, each opening its window (the shared `Modal`; a sheet on the phone). One column across the page on
the phone and an upright tablet; where the page is 860px or wider, two columns (profile and Choices; For orders and Your data)
under the title, across the whole width. On a phone shorter than 390×844 the rows scroll inside their own area; the page
never moves. On the phone the rows are 48px and the group titles smaller, so it fits a 390×844 phone. Why: one 640px
column ran 144px off a 1024×768 tablet and 80px off a 390×844 phone, and left the sides of a computer empty.
- **Profile:** photo (Lana's illustration by default for everyone, the customer's own photo, or none: initials;
  CUSTOMER PHOTO RULE, `set_my_photo`), name, nickname (others at a table see it).
- **Choices:** theme (Light, Dark, Automatic, saved on the account), language, install the app.
- **For orders:** phones, delivery addresses (city search), debts to confirm or deny (DEBT CONFIRMATION RULE), Chats
  (Open to chat on or off, `set_enable_chat`, CUSTOMER CHAT RULE point 0: off, nobody at a restaurant sees you or can
  ask you, and requests waiting for you are declined; then the people you blocked, with unblock). Why the switch: a
  customer who wants a quiet evening keeps their nickname for gift wishes and is still left alone. Rows as designed: icons as tall as the words, small grey values and arrows,
  Theme with the sun icon, Delete my account in red, Log out with no icon. The card at the top opens Your photo as
  designed (the photo, Remove photo, Choose photo); its name row opens Your name (name and nickname, Back to the photo).
- **Your data:** delete my account (cannot be undone: CUSTOMER ACCOUNT DELETION RULE), log out.

Every write goes through the cloud API. Logic: `useAccount()` → `profile`, `account` (`shared/services/customer.ts`).
