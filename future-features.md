# Future features

Ideas the owner wants later. They are NOT part of the app yet: never build from this file
without the owner's OK. When a feature is built, remove it from this file in the same change
that writes it into `sql/`, the docs and the code.

---

## Pay a bill by scanning a QR code (no app needed)

**What it does:** anyone can pay a bill with their own payment app, without installing ours.
1. On the bill, staff tap "Pay by QR". A QR code appears on the screen (or is printed on the
   receipt).
2. The customer scans it with their phone camera. It opens a public web page for that bill: the
   business name, what is left to pay and the payment choices (the business's active gateways).
3. The customer confirms and pays through the gateway. The money goes straight into the
   business owner's own account; Fasolya never holds it.
4. Once the gateway confirms the payment, a `reservation_transaction` row is added to that bill
   with its `id_gateway_payment`, the same way as a bill paid from the customer app.

**Why:** a walk-in customer without our app can still pay by wallet or card, and the payment
lands on the bill by itself. Example: a man at table 5 wants to pay 45,000 IQD with ZainCash;
today the cashier must check his phone screen and type the payment by hand as `transfer`, and a
typing mistake makes the drawer report wrong.

**Builds on:** the payment gateway tables (`payment_provider`, `business_payment_gateway`,
`gateway_payment`, `gateway_refund`), with `gateway_payment.id_reservation` set, as for a table
customer paying the whole bill from the app.

**Points to settle before building:**
- The link must not be guessable (a random token, not the bill id). Why: with `/pay/412`
  anyone could change the number and see another table's bill.
- The page shows only the business name and the amount left, never the lines, names or phones
  on the bill. Why: the link can be forwarded or photographed.
- The amount is what is left on the bill when the page is opened, worked out by the database;
  the page never sends it. The same cases as paying from the app apply: two people pay at once,
  the bill is closed while someone pays, a dish is added after paying.
- The link stops working once the bill is closed, and after a time limit.
- Check which Iraqi providers allow paying from a web page opened by a QR code (not checked yet).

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
