# Your table (`apps/customer/app/[slug]/(restaurant)/table/`, go.fasolya.com/<slug>/table)

**For:** a customer seated at a restaurant: order to the table, see the bill, gifts and chat.
**Who:** a signed-in customer seated at this place (`get_my_seat`); anyone else sees "Scan the QR code on your table".
Restaurant only: the `(restaurant)` group's `layout.tsx` sends other types to the place's page.

A table is always named in full, its letters then its number ("Table A5"), on this page, in the bell, in Orders and on a wish (the
database gives it so, 0216; 2026-12-04). Why: A5 and B5 both showed as "Table 5", so Lana's gift could be taken for another table's.

Its title is the table ("Table 1"), under it "At <place> · since <time>", and Back goes to Places, as designed. On large
screens the card beside the Bill tab starts with the total so far, the Gifts tab's with "Your gift".

Four tabs, each showing one thing (owner, 2026-11-27: everything at once was too much). `?tab=menu|bill|gifts|chat`
opens one directly (the bell's cards use it), `&chat=<id>` opens a chat. The address is the only place the open tab and chat
are kept (`table.address.ts`, 2026-12-03). Why: "Open chat" in the bell changes the address; read only when the page first
opened, it did nothing for a customer already sitting on the page.

| Tab | Large screens | Phone |
|---|---|---|
| Menu | your orders at this place (below), sections on the side with the list / cards switch on top (a row of pills on an upright tablet), the dishes (rows or cards), the order card beside them | your orders at this place, section chips with the list / cards switch at their end, dishes (rows or cards, as on the place's page), the floating bar opens the order |
| Bill | your orders at this place and the bill; beside them Ask for the bill and Leave table | the same, one column |
| Gifts | the wishes here; beside them your gift card (used this month, gifted and waiting for staff, your wish, or Make a wish; a placeholder until your orders are loaded, so it never says "unused" by mistake) | your gift card, then the wishes |
| Chat | Open to chat, the people here with each one's state; beside them the open chat | Open to chat, the people; a chat opens full screen with Back |

**Your orders at this place** (top of Menu and Bill, owner 2026-11-29): each order sent to the table and not yet on the
bill, with its time and state: "waiting for approval" (with Cancel this order), or "not accepted" (the staff's reason, if
any) or "not answered in time", with "Ask the staff, or order again." A refused one shows only if it was sent since the
customer sat down. A dish sent with a note shows it in grey under its name. Why: after Place order the customer stayed on Menu and the order showed only under Bill, and a refused
one simply vanished, so they did not know what happened. An approved order leaves the list: it is on the bill.

**The chat follows the newest message** (owner, 2026-11-29): opening a chat, a message arriving and a message sent all
scroll the messages to the last one (a glide; a jump with reduced motion). Why: a new message landed below the fold and
the customer did not see it.

**A chat is read 50 messages at a time** (owner, 2026-12-19; `messages`, `CHAT_PAGE`, `joinChatPage` in
`shared/services/customer.ts`): it opens on the newest 50; scrolling up near the top reads the 50 before them, with
placeholders above while they come, and "Start of your chat with Lana" once the first message is reached. A message that
arrives or is sent reads only what came after the last one shown, so the older ones already read stay, and none shows twice;
a phone away while more than 50 came starts again from the newest 50. The older ones put above leave the screen where it was
(the box moves down by as much as the old first message did; the browser's own anchoring is off). Each chat's reads wait for
each other, so each one starts where the one before it ended. Why: the whole chat in one read stopped at the cloud's 1,000
rows, so a long chat never showed its newest messages. Example: Lana's "I'm outside" (`customer_chat_message.id` 1001) was
saved, and neither phone showed it. Tests: `customer.int.test.ts` ("a long chat"), `table.test.ts`.

| Button | What it does |
|---|---|
| Invite a friend | Shows the bill's join QR (`get_my_bill`'s join code) with Copy link; a friend scans it or opens the link and joins this table while the bill is open (JOIN CODE RULE: sharing the code is how guests invite). |
| Cancel this order | Cancels an order still waiting (`cancel_pending_order`). |
| Whole table / Only mine | A switch over the bill (owner, 2026-12-12, 0292): Whole table lists every dish and the table's total; Only mine lists only the dishes this customer ordered from their own phone (`get_my_bill`'s `mine`) and what they come to (`my_total`, "Your dishes", with their share of the bill's discount, in proportion to what they ordered, 0293: 10% off the bill is 10% off theirs, and 5,000 off an 18,000 bill takes 4,583.333 off 16,500 of dishes; exact, never rounded to whole numbers, 0342: a $3.50 coffee and a $2.50 tea are $6.00, not $7). A dish the waiter typed in is nobody's own. Nothing tells who else ordered a line. Why: a guest who leaves early knows what to pay without asking for the whole bill and stopping the table. Example: Sara ordered two grills from her phone; Only mine shows them and 30,000 while the table's total stays 48,000. Kept on this device until the page closes. |
| Ask for the bill | `ask_for_bill`; then shows when you asked. At a hybrid shop the ask is kept on the seat too, and the shop PC lights the table on the waiters' tablets (0184). |
| Pay online | Shown when one of the place's ways to pay (ZainCash, FastPay, Qi Card) is on and something is left or pending; with more than one, the window starts with **Pay with** to choose (`pay_methods`, 0299) (`get_my_bill`'s `pay_online`; ONLINE PAYMENT GATEWAY RULE, 0296, owner 2026-12-13). Its window: Pay full (what is left), Pay mine (my dishes with my share of the discount) or Custom (up to what is left, a whole number of what the provider can charge: whole dinars for ZainCash, FastPay and Qi Card, else AMOUNT_DECIMALS from the database, 0342), each amount worked out by the database, exact and only the amount charged down to the provider's step (`start_online_payment`, through the payment-gateway cloud function), then **Pay with <provider>** opens the chosen provider's page; Back from it without paying finds the table page working again, the payment just started shown as pending (`shown-again.ts`, docs/customer/README.md, Back from a payment page). On the way back (`?paid=<try>`) the app asks the cloud function to confirm it once, which asks the provider itself: "Paid. It's on the bill.", "The payment didn't go through. Nothing was taken.", or not confirmed yet. A phone that never comes back (signal lost, tab closed) is caught by the payment sweep a minute or two later: the cloud asks the provider itself and the bill gets the payment (ONLINE PAYMENT GATEWAY RULE point 9, 0302). Under the bill, **Paid online** lists my own tries (paid, waiting for confirmation, not paid). Before paying, the window shows where the bill stands, worked out by the database exactly as Pay charges (`get_my_bill`'s `pay_amounts`, 0339): Bill total, Paid, **Pending until confirmed** (anyone's payments on their way, also while a shop PC has not taken one yet, 0338) and **Left to pay**, which Pay full charges; with a payment pending a highlighted line advises waiting until it is confirmed before making a second payment, and when everything left is pending the choices step aside and Pay is off. The row on the Bill shows what is left, or "Pending until confirmed". Why: Ali read 40,000 and was charged 25,000 while Sara's 15,000 was pending (owner, 2026-12-15). A refused tap reads the bill again, so the numbers are never old. My own earlier tap is never called someone else: it already reached the provider's page (PAYMENT_STARTED: wait a few minutes) or it ended (PAYMENT_TRY_FAILED: tap Pay again), and after either, or after the provider did not answer, the next tap is a new try; a "Try again" with another provider is never given the first provider's try (0314). Every message names the way chosen ("Qi Card didn't answer"), never always ZainCash. While the place moves between the cloud and its shop PC, paying online is paused: "pay the cashier" (PAYMENTS_PAUSED, point 11, 0307). Example: Sara taps Pay mine, pays 30,000 on ZainCash's page, and comes back to the bill showing it paid. |
| Leave table | Window first (chats are deleted for both, the QR code is needed again), then `leave_table`. |
| Make a wish / Wish for it | One dish (`create_gift_wish`); one gift a month at each restaurant (GIFT WISH RULE). |
| Cancel my wish | Takes the wish back before anyone gifts it. Once gifted, the card says "Cola can is gifted to you · Table 4 gave it; it comes once staff approve" and Cancel is gone (`list_my_orders`' `gifted`, `gifter_table`, 0152). Why: Cancel was still offered and then refused (WISH_ALREADY_GIFTED), and the wisher was never told who gave it. |
| Gift it | Window first (the price goes on your own bill), then `gift_wish`. A bill with no table (from a booking) gets the window's lines without a table number. Why: they said "your bill, table .". |
| Open to chat | The customer's own chat switch (`set_enable_chat`, CUSTOMER CHAT RULE point 0), the same row as Account → Chats (owner, 2026-12-02). Off: nobody here sees them or can ask them, and requests waiting for them are declined at once; chats already open stay. Shown once their account is read. Why here too: a seated customer who wants a quiet evening went to Account, away from the table, to find it. |
| Ask to chat / ✓ / × | `request_chat`, `answer_chat`; every chat starts with a request (CUSTOMER CHAT RULE). Asking needs your own nickname: without one it says "Set a nickname in Account first" (`NICKNAME_REQUIRED`, 0151). Why: the other person sees only people with a nickname, so the request would wait unseen. A customer who turned chat off (Open to chat, here or in Account → Chats) is not in the list and gets "Your chat is off" if they ask (`CHAT_OFF`, 0153); asking someone whose chat is off gets the same words as a block (`CHAT_UNAVAILABLE`). |
| Open / Send / Block | The chat, a message (`send_chat_message`), blocking (`block_customer`). Messages are locked on this phone and opened only by the two phones (CHAT ENCRYPTION RULE, 0298): under the chat's head, six pictures both people check are the same on their screens ("Check Sara sees the same pictures. Then only your two phones can read this chat."); a message locked for another device of this account says "Sent to your other device. It can't be read on this one." |

**Each chat keeps its own messages and half-written text (2026-12-03):** switching from Lana to Sara shows Sara's, or
placeholders until they are read, never Lana's. A sent message leaves the box at the tap; if it did not go out it comes back,
before anything typed since, and nothing typed meanwhile is wiped. Why: Lana's messages stood under Sara's name for a moment,
and what was written to Lana could be sent to Sara.

**Never a wrong answer while something is not known (2026-12-03):** "You are not at a table" and a bill's total show only once
the cloud answered; a failure says why, with Try again, and reads again by itself when the internet is back; the bill shows
placeholders while it loads, never 0. While the restaurant takes no orders from the app, the Menu tab says so. Why: one failed
read left a seated customer on "You are not at a table" until they closed the app. Guard: `table.test.ts`.

Reads every 20 seconds (bill, wishes, people, chats), the chats also at once when the address names a chat (one just accepted in the bell), and live through Realtime while seated (chat changes, messages); once a lost connection is back it reads the chat again.
Every refusal has its own message (`tableErrorKey`). Logic: `useTable()` (`table.logic.ts`) → `place`, `table`, `orders`, `account` (the switch; the profile from `useSession()`)
(`shared/services/customer.ts`).

**Large screens and tablets (owner, 2026-11-29):** the wishes, the people here and your orders waiting are cards side
by side, as many as fit; on the Bill tab, where the page is 720px or wider, your orders waiting sit beside the bill
instead of above it, and the bill alone keeps a receipt's width (560px). The phone keeps its lists. Why: rows stretched
across the page left most of it empty.
