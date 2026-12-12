# Customer services (`shared/services/customer.ts`)

Every outside dependency of the customer app as one interface (CLAUDE.md section 5). The app picks the
implementation in `apps/customer/services.container.ts`; logic hooks get it with `useCustomerServices()`
(`customer-services.tsx`, its own provider: a customer login has none of the staff services).

| Service | Calls | Notes |
|---|---|---|
| `auth` | Supabase Auth email code (`supabase/email-code.ts` and `supabase/device-login.ts`, shared with the staff app's owner login), Supabase Auth passkeys (`supabase/passkey.ts`): `continueWithPasskey()` is the one tap: it signs in when this browser knows a passkey of ours (or in the installed app), else (or when that window was closed) makes a new account through the `customer-signup` cloud function, saves the passkey (the phone's window says "Fasolya"); the account is made at the login's name step (0291); when the finger is not placed, `dropPasskeySignUp()` has the function remove that login at once (owner, 2026-12-12: nothing kept), `get_my_profile`, `register_customer` (a name and a nickname, both required: 0291), `hasPasskey()` (a Face ID login closed at the name step comes back to it) | `current()` gives the email and the account (null until the name step; `profileComplete()` says the name step is done, also for an account made before 0291 with no name or nickname); a Face ID account's stand-in address (`…@passkey.fasolya.com`) is given as "" and never shown. With no internet it fails (OFFLINE, TIMEOUT), never "nobody". `signOut()` ends this device's login only and never fails, also offline; deleting the account ends it on every device. |
| `signIn` | Supabase Auth passkeys (`passkeys`, `addPasskey`, `removePasskey`), its email change (`sendEmailCode`, `confirmEmailCode`), then `set_my_customer_email` through the cloud API | Account's Sign-in rows (PASSKEY SIGN-UP RULE). `removePasskey` refuses the last way in (LAST_SIGN_IN). Tested on the development project by `supabase/passkey.int.test.ts` with a software passkey, only when `FASOLYA_PASSKEY_TEST=1` (it makes real accounts); the passkey half is skipped while the project has passkeys off. Error codes: `supabase/passkey.test.ts`. |
| `profile` | `update_my_profile`, `set_my_customer_language` (`setLanguage`) | Name, nickname, the look (light, dark or automatic) and the app language: both follow the customer to any device (0199). |
| `places` | `search_businesses`, `add_favourite_business`, `remove_favourite_business` | 30 a page; pinned first. |
| `profile` (photo) | `set_my_photo`, Storage bucket `customer-photos` | The default illustration, the customer's own photo, or none (CUSTOMER PHOTO RULE). |
| `place` | `get_business`, `get_menu`, `get_my_seat`, `checkout` | A place's page and the table it sits at; checkout keeps the price shown (SHOWN PRICE RULE) and sends each dish's note for the kitchen. |
| `readPlace` (not a service: a function) | `get_business` as a visitor | Read on the customer app's server for a shared link's preview and what search engines are told about the place (`[slug]/layout.tsx`; `inSearch`: its owner listed it); no session kept, gives up after 3 seconds. Why a function: it runs on the server, where no customer is signed in. |
| `readSearchListings` (not a service: a function) | `list_search_listings` as a visitor | The places whose owners listed them, for `go.fasolya.com/sitemap.xml` (`app/sitemap.ts`, SEARCH LISTING RULE); gives up after 10 seconds. |
| `orders` | `list_my_orders`, `list_my_visits`, `cancel_pending_order`, `restore_cancelled_order` | Orders on their way, History's past bills. The customer who cancelled can send that order back to waiting. An accepted order says which waiting one it was (`group`, 0215). |
| `account` | `add_contact`, `remove_contact`, `add_location`, `remove_location`, `list_my_debts`, `answer_debt`, `list_my_debt_requests` (`debtRequests`), `answer_debt_request` (`answerDebtRequest`, through the cloud API), `list_my_blocks`, `unblock_customer`, `set_enable_chat` (`setChat`), `delete_customer_account` | Account's rows and the bell's debts; `setChat` also from the table page's Chat tab. |
| `table` | `join_reservation`, `get_my_bill` (each line says whether it is the customer's own, with `myTotal`: 0292), `ask_for_bill`, `leave_table`, `list_gift_wishes`, `create_gift_wish`, `gift_wish`, `list_people_here`, `list_my_chats`, `request_chat`, `answer_chat`, `send_chat_message`, `block_customer`, Realtime | The table page and the bell's chat cards; `watch()` follows chat changes live while seated, and calls again once a lost connection is back, so a message sent while the phone was offline shows at once (`supabase/live.ts`: `onReturn`). |

**Reads** go straight to the database as the customer's own login. **Writes** go through the customer cloud API
(`customerApi`, `cloud/functions/customer-api`), which runs them as the same login and logs a failure for the
developer (WHO LOGS A FAILED ACTION). Every call gives up after 10 seconds (TIMEOUT) and fails with the database's own
code. Implementation: `supabase/customer.ts`, tested on real rows in `supabase/customer.int.test.ts` on the development
copy of the cloud database (NO DUMMY DATA RULE): two customers sign up with an email code, find Riva, join her tables by
their QR codes, chat, block, take a debt the owner put on their account, and delete their accounts. Why: the pretend one
answered what its writer expected; the real rows showed that a debt came without its currency (fixed in 0191) and a
garbled QR code answered "Something went wrong" (now `join` refuses a code that is not a uuid's shape as NOT_FOUND). Not covered there: the own photo (file storage) and live chat
updates (Realtime), which the development copy does not answer.
