# Future features

Ideas the owner wants later. They are NOT part of the app yet: never build from this file
without the owner's OK. When a feature is built, remove it from this file in the same change
that writes it into `sql/`, the docs and the code.

---

## Pay a bill by scanning a QR code (no app needed)

**What it does:** anyone can pay a bill from their own phone, without installing our app and without waiting for staff.
1. On the bill, staff tap "Pay by QR". A QR code appears on the screen (or is printed on the
   bill the table gets, sql/RULES.md: BILL PRINT RULE).
2. The customer scans it with their phone camera. It opens a public web page for that bill: the
   business name, what is left to pay and the payment choices (the business's accounts that are switched on:
   ZainCash, FastPay, Qi Card).
3. The customer pays on the provider's own page. The money goes straight into the
   business owner's own account; Fasolya never holds it.
4. Once the cloud has asked the provider and it answers "paid", the payment goes on that bill by itself as a card
   payment noted with its provider and try ("Qi Card · online payment 812"), the same way as a bill paid from the
   customer app (sql/RULES.md: ONLINE PAYMENT GATEWAY RULE, points 7 and 8). Staff type nothing and mark nothing.

**Why:** a walk-in customer without our app can still pay by wallet or card, and the payment
lands on the bill by itself. Example: a man at table 5 wants to pay 45,000 IQD with ZainCash;
today the cashier must check his phone screen and type the payment by hand as `transfer`, and a
typing mistake makes the drawer report wrong.

**Builds on:** Pay online as it is built (ONLINE PAYMENT GATEWAY RULE): `business_payment_gateway` (the business's
accounts), `customer_online_payment` (one row per try), the `payment-gateway` cloud function (starts the payment and
asks the provider), `payment-sweep` (a phone that never comes back), the shop PC taking paid tries in hybrid
(`list_online_payments`, `apply_online_payment`, `mark_online_payments_taken`) and Corrections for a try paid after its
bill closed. Only the way in is new: a public page, a link per bill, a start with no login, and the QR on the Bill
page and the printed bill.
(Replaced 2026-12-19: this entry named `payment_provider`, `gateway_payment`, `gateway_refund` and
`id_gateway_payment`, an earlier design that was never built.)

**Settled (owner, 2026-12-19):**
- All three providers can be paid from a web page opened by a QR code: each one is started by our cloud and answers
  with the address of its own page, which opens in any phone browser (`zaincashStart`, `fastpayStart`, `qicardStart` in
  `cloud/functions/payment-gateway/gateway.ts`). (Replaced: "check which Iraqi providers allow it (not checked yet)".)
- It is Fasolya's QR for one bill, not the provider's fixed QR that a shop prints once. Why: with the fixed QR the
  customer types the amount in the provider's app and the provider knows nothing of the bill, so staff would have to
  find the payment in a list and mark the bill paid by hand. Example: tables 4 and 7 each owe 25,000 and pay in the
  same minute; the list shows two payments of 25,000 and the cashier marks the same one on both bills.
  So no staff screen of "recent payments" with "mark as paid": the bill itself shows the payment.

**Points to settle before building:**
- Build it only after Pay online has taken one real payment end to end with each provider (pending-issues.md: Online
  payments). Why: two unproven parts together; a payment that fails would not say which part is wrong.
- The link must not be guessable (a random token, not the bill id). Why: with `/pay/412`
  anyone could change the number and see another table's bill.
- The page shows only the business name and the amount left, never the lines, names or phones
  on the bill. Why: the link can be forwarded or photographed.
- The amount is what is left on the bill when the page is opened, worked out by the database;
  the page never sends it. The same cases as paying from the app apply: two people pay at once,
  the bill is closed while someone pays, a dish is added after paying.
- The link stops working once the bill is closed, and after a time limit.
- A payer with no account: `start_online_payment` takes only a customer login seated at the bill (NO_PERMISSION,
  NOT_SEATED), and `customer_online_payment.id_customer` is NOT NULL. Decide how a try with no customer is saved, and
  which choices it gets: "Pay full" and "Custom" only, since "Pay mine" needs the payer's own dishes.
- A page with no login can hold the bill: a started try holds it 15 minutes once the provider gave its page
  (`fn_online_payment_holds`), and meanwhile the others read "someone is paying". Example: someone photographs table
  5's QR, opens the page and leaves it; nobody at table 5 can pay online for 15 minutes, and they can do it again.
  Proposed: a shorter hold for a try with no account, and a limit on how many tries one link may start.
- Who paid: a payer with no account has no name; the bill would show only the provider and the try. Not checked:
  whether a provider answers with the payer's name or phone, and whether we may show it to staff.
- Hybrid: the link and its tries live on the cloud, as every online payment does, while the bill lives on the shop PC.
  Decide who makes the link (the cloud, as it makes `join_table`) and what the Bill page shows with no internet
  (no QR, since no online payment can be taken then).
- What each provider charges the business per payment (not checked). Why it matters: with a high fee owners may not
  switch online payments on at all.
- Not checked: whether any of the three gives a "recent payments of this merchant" service. Only needed if the owner
  ever wants the provider's fixed QR after all; today the code only asks about one payment it started itself
  (`zaincashStatus`, `fastpayStatus`, `qicardStatus`).

---

## Shop from other businesses (offers between businesses)

**What it does:** a subscribed business buys what it needs from other businesses on Fasolya, and can propose its own
price (an offer) that the selling business accepts or declines.
1. A business marks products it sells to other businesses.
2. Another subscribed business finds them (search, like the customer app's directory), and orders at the price shown or
   proposes an offer.
3. The seller accepts or declines; an accepted order becomes the buyer's supplier invoice and the seller's sale.

**Why:** owners lose hours driving from shop to shop to find a product. Example: Riva runs out of cups on Friday; she finds
them at a wholesaler on Fasolya, offers 90,000 IQD instead of 100,000, and the wholesaler accepts.

**Already announced:** fasolya.com lists it as "Coming soon" for subscribers, on Home, in Features and in Price (owner,
2026-12-06; docs/website/restaurant/README.md). When it is built, remove "Coming soon" from those texts in the same change.
The page also says other businesses find what you sell to them, so a bigger market: build the seller's side, not only buying.

**Points to settle before building:**
- How it links to the existing supplier and invoice tables (the seller as the buyer's `supplier`), without one business
  ever reading another's rows (BUSINESS ISOLATION RULE): the offer lives in a cloud-only table both sides reach only
  through functions.
- Who delivers, and how payment between two businesses is recorded (cash on delivery first?).
- Whether the buyer, the seller or both need a subscription.

---

## Ask for any report in plain words (owner, 2026-12-12)

**What it does:** on a Reports page of its own, the owner types what they want in their own words ("sales of each dish
last month, best first", "which waiter closed the most bills on Fridays") and gets a table built for them, with an Export
button (a spreadsheet or a PDF). Claude reads the request and picks what to show; the database answers it.

**Why:** every business wants different figures, and each one built by hand takes days. Example: Riva wants to see whether
her lunch menu sells better on weekdays; today nobody can show her without a new report being built.

**How it stays safe (the points to keep, owner 2026-12-12):**
1. Claude never decides whose data it sees: every query runs as the owner's own login, so the database's row rules
   (BUSINESS ISOLATION RULE) keep every other business out, exactly as in the app; the business never comes from Claude.
2. Read only: nothing it runs can change or delete a row.
3. Claude writes no SQL. It picks from a fixed set of report functions in `sql/` (sales, dishes, staff, stock, debts,
   expenses…), each already tested with its attack tests, and only fills in their choices (the period, the grouping, the
   sort, the filters). Why: a written query could find a way around a rule; a function's choices cannot.
4. A time limit and a row limit on every report.
5. Every number says how it was worked out, so the owner can trust it.

**Cost (checked 2026-12-12 on platform.claude.com):** one report is about one request of a few thousand words to Claude.
With Claude Haiku 5.5 ($0.10 in and $0.50 out per million tokens for prompts under 100,000) that is about $0.001 a report;
with Claude Sonnet 5.5 ($2 in, $10 out) about $0.02. A busy owner asking 100 a month costs about $0.10 on Haiku or $2 on
Sonnet. Set a monthly number of reports per business, or keep it for a higher plan.

**Points to settle before building:** which model (Haiku first, Sonnet if its choices are often wrong); the monthly limit
and what the owner sees when it is used up; which report functions to build first; whether staff with view_reports may
use it too; how the request and Claude's answer are logged (never the business's rows, only the choices made).

---

## Insights: margin watch on dishes, a stock variance check, and expiry alerts

The owner agreed to these on 2026-12-15, with the Insights page (0355, 0356). They are not built yet, because the first two
need something the database does not have.

**Margin watch:** when an ingredient's price goes up, list the dishes that now earn less, so the owner knows what to
reprice. Example: chicken goes from 6,000 to 7,500 a kg; the grill plate's profit falls from 6,000 to 4,800.

**Stock variance check:** compare what the dishes sold should have used with what really left the shelf; a gap is
waste, over-portioning or theft. Example: 120 grills sold should use 30 kg of chicken; 36 kg left the shelf.

**Expiry alerts:** a bell card (and push) a few days before a batch expires while stock is still there, so the kitchen
uses it first or runs it as a special. The numbers already exist: Insights → Forecast shows "Will expire" for each
product (insight_forecast); only the alert itself is missing.

**Why not built:** a dish made to order has no recipe in the database: product_prep holds one cost typed by hand, and
ingredients leave stock only as the end-of-day estimate (record_consumption). Without a recipe (which ingredients, how
much of each per dish) neither the dish's cost from today's prices nor the use a sale should have caused can be counted.

**Points to settle before building:**
- A recipe table (dish → ingredient, quantity per dish, in the ingredient's unit), who may edit it (manage_menu?), and
  whether a sale then takes the ingredients out of stock by itself (replacing the end-of-day estimate) or only compares.
- For expiry alerts: how many days ahead, who gets the card (the owner, stock_loss, receive_stock?), and once a day or
  once per batch.

---

## Closing summary sent to the owner (owner, 2026-12-23)

**What it does:** when the business closes for the night, the owner gets one short message on their phone with the day in it,
without opening the app: sales and how many bills, cash and card, discounts, dishes taken off bills, and what is low in stock.

**Why:** the Dashboard shows today only to an owner who opens it. Example: Riva is at home on a busy Friday and never opens the
app; at 00:30 the message says 1,850,000 IQD in 92 bills, 6 dishes taken off and 3 products low, so she asks about the 6 dishes
the same night.

**How it knows the business closed (owner, 2026-12-23):**
1. The owner sets opening hours in Settings: for each day of the week, a start time and an end time.
2. At the end time, a cloud job looks at the last half hour. No bill opened and nothing sent in it: closed, the message goes.
   Something was: it looks again later, until half an hour is quiet.
3. Each message covers everything since the last one was sent, never "today by the clock". Why: nothing is missed and nothing is
   counted twice, whatever hour a bill was opened. Example: table 4 opens at 23:00 and orders again at 02:00; both are in the
   same message.

**What is already there:** `business.timezone`; the owner's own push (`push_outbox`, audience 'owner', as the paid time reminder
uses); LOW STOCK RULE; report_period_sales (bills, total, discounts), which takes only a start, so it needs an end too.
There are no opening hours, no "closed" and no shifts in the database today.

**Points to settle before building:**
- The way it is sent: a push notification (free, already built), WhatsApp or an email. WhatsApp goes through Meta's Cloud API and
  needs a phone number of its own (a separate SIM, not the owner of Fasolya's personal number) and a message text Meta approves;
  an owner in Iraq costs $0.0079 a message, about $0.24 a month for one a day (checked 2026-12-23, Meta's rates of October 2026).
- An end time after midnight belongs to the day it started. Example: Friday 12:00 to 02:00 ends on Saturday at 02:00.
- A "Close the day" button for staff with a permission of its own, besides the hours, or the hours alone. The hours stay either
  way. Why: people forget to tap.
- How long it keeps looking when it never gets quiet, a day with no hours set, and a day with no sales (a message or none).
- Hybrid: the bills are on the shop PC until they sync. Decide whether the message waits for them or says what is missing, so an
  internet outage never sends "0 sales".
- A refund or a correction made after the message was sent: it counts in the next one (REFUND DAY RULE).
- Whether a business with no paid time left gets it, and its four languages.
