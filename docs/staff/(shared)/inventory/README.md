# Inventory (`apps/staff/app/(shared)/inventory/`)

What it is for: how much of each product kept in stock is left, batch by batch, and recording what leaves stock other
than by sale. Every business type uses it.

- Who sees it: staff; stock out and cancelling it need `stock_loss`, the Low limit `receive_stock`; costs show only to the
  owner, `view_reports` or `receive_stock` (read_costs). The database checks each.
- Data: `shared/services/inventory.ts` (`list`, `product`, `setLowLimit`, `loss`, `cancelMovement`; `correct` and
  `removeBatch` are the Supplier page's): reads `product` (what is left and Low: item_left, 0368), `product_finish`,
  `product_finish_movement` (sales left out), `currency`; costs only through read_costs (COST READ RULE); writes only through
  set_low_stock_limit, record_damage, record_write_off, record_consumption, cancel_movement.
- **Every batch comes on an invoice, and is fixed there (owner, 2026-12-19; STOCK FROM AN INVOICE RULE, 0371):** no batch is
  made here: what the kitchen makes is a prepared product with a kitchen cost and no stock, so Made batch, Correct and Delete
  were taken off this page. Why: Made batch could only add stock to a bought product. Example: 10 kg "made here" on Basmati
  rice (product_finish.id_invoice NULL), stock no invoice ever bought.
- **A bought batch is fixed on its invoice (owner, 2026-12-19):** returning it to the supplier, correcting it and deleting it
  are done on the supplier's page, on the invoice it came on (docs/staff/(shared)/suppliers/supplier/README.md, One line of
  the invoice). Here it only goes out as damaged, expired or used, with one line under Stock out saying where it is fixed
  ("Bought on invoice 5: correct, return or delete it on Baghdad Wholesale's page"), and its returns show under Stock out
  as history (a tap does nothing). Why: the invoice was entered on the supplier's page, so staff look for its fixes there.
  Example: 10 kg of rice on invoice 12 should have been 8; the fix was here, under Rice's batch, where nobody looked.
  A batch made here before 0371 has no invoice: it shows "Made here", is sold and taken out as before, and is no longer
  corrected or deleted anywhere.

## What staff see and do
As designed in `parked/apple-design/` (owner, 2026-11-27).
- **Top bar:** All, In stock, Low and Out as a segmented switch with their counts, and the search (large screen).
  (Replaced 2026-12-19: **Made batch**, which recorded a batch the kitchen made: STOCK FROM AN INVOICE RULE.)
- **Products:** on a large screen one dense table: Product, Section (its menu section), Left with a bar of what is left,
  Cost each (up to 6 decimals when it is below 0.01, so a napkin shows $0.0005, never $0: UNIT COST RULE, 0349), Value, Soonest expiry, and Low, Out or Off; the chosen row in the light orange tint (2026-12-07); under it "50 of 64 products · N
  batches" and the stock's value. On a tablet and a phone a rounded list under the search: name and section, the state,
  the bar and what is left, with the sort (the column and its arrow) and "50 of 64" above it. A large screen and a tablet
  show the first product's batches at once; on a phone a tap opens them.
  - **Sorted, 50 at a time, counted** (STRICT SCREEN RULES 18): tapping a heading sorts every product by it, tapped again
    the other way, its arrow showing which; by Product A to Z from the first load. 50 load at first and 50 more as the
    person scrolls, until "All 64 loaded". The database sorts, counts and pages them (list_stock, TABLE READ RULE), and the
    footer's batches and value are over every matching product. Why: sorting only the 50 loaded would show the dearest of
    those 50 as the dearest stock. Cost and Value sort only for a login that sees costs: the order alone would tell the
    others which product costs most.
  - What is left and Low are product.item_left (0368). The bar, cost each, value and expiry come from the batches that still hold some: the bar is what is left of what
    they held; value is each batch's units left at its own cost (base currency), cost each that value per unit; a login
    that may not see costs sees "—" and no stock value (COST READ RULE).
  - **Low** (owner, 2026-12-15; sql/RULES.md: LOW STOCK RULE, 0353): at or below the number set for that product, in its own
    unit. Its whole row is tinted with an edge, "warns at 5" stands under what is left, and **Low** in the top bar lists
    every such product, the ones with none left too (their badge says Out): what to buy. No number set, no warning. It is
    set or changed in the product's heading (**Set limit**, a window of its own; `receive_stock`); saved empty, the warning
    is off. Why: before, Low was whatever was under a quarter of its batches, which nobody could change. Example: 24 kg of a
    100 kg delivery said Low, and 2 kg of a 5 kg one did not; now 5 set for rice says Low at 5 kg.
- **The chosen product (on the right):** its section and what it is kept in, its name, what is left and its value; then
  **Stock out**, a grey button for the chosen batch, and under it where a bought batch is corrected, returned or deleted;
  its batches, live batches first with expired and soonest-expiring at the top (matching FEFO sales and sql/RULES.md `record_write_off`), then depleted batches newest first: invoice N and its supplier (the same number Suppliers shows; "Bought" for a login that may not read invoices, never "Invoice 0", owner, 2026-12-06) or made here, the date, a bar,
  how many of how many, the cost of one unit and the expiry. A tap chooses a batch (an orange edge); the first live
  batch (expired / soonest-expiring) is chosen by default. Under them the stock outs, each with its kind, how many and
  the note (a cancelled one stays, faded).
  - Batches (live expired/soonest-expiring first, then depleted newest first) and stock outs (newest first) come 50 at
    a time, each with 50 more as the person scrolls to its end, and "All
    312 loaded" at the end (the shared `PageEnd`, shown only for a product with more than 50; STRICT SCREEN RULES 18,
    2026-12-11). The stock outs are read by `list_stock_outs`, which counts them and says which were cancelled; the
    batches straight from their table, 100 a read, with their count; a read again after a save keeps how many were
    shown. Why: both were read all at once (batches silently stopped at 200). Example: a bakery records the flour it uses
    every day (product_finish_movement.type 'consumed'); after a few years 3,000 rows did not come in one 10-second read,
    and Flour never opened.
  - The batches shown are always the ones read for the product in the heading; until that product's own answer comes,
    the part shows its placeholders and Stock out waits (`useRecord`, shared/ui/record.ts; owner, 2026-12-08). Why: the
    heading changes on the tap, the batches when the database answers. Example: Rice tapped, then Flour, on slow Wi-Fi;
    Rice's late answer showed Rice's batches under "Flour", and Stock out took 2 kg from a Rice batch while it said Flour.
  - A product that leaves the list closes (`pickedGone`, owner, 2026-12-08): the phone goes back to the list, a large
    screen and a tablet open the first product again. Why: it stayed open with no row to show. Example: on a phone with
    "In stock" chosen, Lana took Rice's last 3 kg out; Rice left the list and her screen showed only "Pick a product",
    with no Back. After a save the batches are read before the list, so a product the list then closes never answers late.
- **Who may press what (owner, 2026-12-09):** Stock out and cancelling one need Stock out (`stock_loss`); the Low limit needs
  Receive stock (`receive_stock`). The page reads them once when it opens, as every staff page does, and
  the line under the top bar names what is missing (docs/staff/not-allowed.md; the owner holds all); a
  button without its permission stays faded, and its help names the permission and that the owner gives it on the Staff
  page. They start faded and light up once known; if that read fails they light up, since the database checks every
  action anyway. Why: every button showed for everyone. Example: Sara, allowed only stock outs, opened Correct (here until
  0371), guessed a total on an empty pad (she may not see costs) and got "no permission". A permission changed while the page is open
  shows the next time it opens; until then a removed one is still refused by the database (NO_PERMISSION).
- **Expired units** (owner, 2026-12-15; list_stock's expired_left, 0350): "5 expired" in red under what is left, in the table, the
  list and the product's heading, and "expired 28 Nov" on the batch itself (with its year when it is not this year's); the expiry day
  itself is still good, in the business's own day. Why: sales take the soonest expiry first, so an expired batch left on the shelf
  makes the counts drift. Example: 10 expired yogurts and 24 fresh, 5 fresh sold; writing off the 10 was refused, since 5 were
  counted as sold from them (sql/tables/product.sql: EXPIRED STOCK RULE, STAFF DUTY).
- **Windows** (ADD AND CHANGE IN A WINDOW): stock out (identifies the targeted batch — invoice/supplier or made here,
  date received, expiry or red expired warning, and remaining units; defaults reason to Expired when the batch is
  already expired; why: damaged, expired or used; how many; a note), cancel a stock out
  (the units go back), and the Low limit.
  - Every window keeps the product it was opened for: its heading, its unit and what Save writes to are that product's, whatever
    the list behind it picks meanwhile (2026-12-15, inventory.saves.test.ts). Why: Made batch (gone since 0371) read the product picked at Save.
    Example: under In stock the cook opens it on Rice; another tablet sells the last rice, the list read again drops Rice and
    opens Flour, and Save put the new rice into Flour's product_finish.
  - A window stays open while it saves; its Save shows it working, and the 10-second limit ends it (2026-12-11,
    inventory.saves.test.ts). Why: closed at once, a refused save showed its error nowhere, or in the next window. Example:
    product_finish.item_left 2, the waiter saves 3 and closes; "not enough stock" is never shown, and they think 3 went out.
  - Stock out's "left" is the batch as the page reads it after every try, never the copy taken when the window opened, and
    "already saved" (REQUEST_KEY_REUSED) empties the number typed (2026-12-11). Why: the window kept the old "left", so the
    cook saved on top. Example: product_finish.item_left 10, 2 saved and the reply lost; the window still said 10, the cook
    typed 3 and saved, and product_finish.item_left became 5 for 2 kg really damaged.
- Staff choose the batch they found the units in (never the oldest by itself: only they know). Every stock out, its
  cancel carries a request key. Why the cancels too (0248): a cancel whose reply was lost answered Try again with
  "Already cancelled", so staff could not tell whether it worked; now Try again shows it cancelled.
  Changed and tapped again after a lost reply, it is refused (REQUEST_KEY_REUSED) only when the first try was saved:
  the page reloads to show what was saved, and the next tap gets a new key (REQUEST KEY RULE). Why: with the old list
  still showing, staff would type the same thing again by hand.
  The key is kept until its action is saved, and after any failed try the page reads again what it shows (2026-12-11,
  guarded by apps/staff/app/request-key.test.ts), so the same button tapped again in the same window never saves twice.
  Each action has its own key: one per batch for its stock out, one per loss for its cancel; a save forgets only its own,
  and the Low limit sends none (2026-12-11, inventory.keys.test.ts). Why: one key
  for the whole page carried over to the next action, and any save cleared it. Example: the 2 kg of rice is saved, its reply
  lost; a flour batch was corrected (here until 0371), which cleared the key, and the 2 kg saved again took 4 kg out of
  product_finish.item_left; or the next stock out on the flour got the rice's key and was refused.
- After a save fails, its fields freeze (FREEZE RULE, owner, 2026-12-16; sql/RULES.md): the same button tapped again
  sends the exact same request with the same key, and the fields cannot be changed. To change anything, staff close the
  window: Close cancels the try, and the next one gets a new key. Why: the key does not carry the typed values, so a value
  changed after a lost reply and retried was answered with the first try's result: the screen said "saved" and the change
  was never saved.
  Only when no answer came (owner, 2026-12-18; RequestKeys.failed, shared/services/request-key.ts): a refusal from the
  database (not that many in the batch, a removed product) saved nothing, since every keyed stock function looks its key
  up before any check (apps/staff/app/request-key.test.ts). So its fields stay open and the next tap gets a new key. Why: the window
  said "Lower the number" over a locked number. Example: product_finish.item_left 2, 3 typed: Save sent 3 again and again
  until the window was closed.
  A save that works unlocks the fields again (2026-12-18, inventory.saves.test.ts). Why: a stock out timed out, saved on
  its second tap and closed its window still locked, so the next window, on bread, opened with every field greyed out.
  The cost the owner accepted: since Close cancels the key, a save whose reply was lost, closed and typed again is saved
  twice. Example: product_finish.item_left 10, 2 kg damaged saved with its reply lost, the window closed and 2 kg saved
  again: product_finish.item_left 6; the second row shows under Stock out and is cancelled there.
  (Replaced 2026-12-16: the key was kept through a closed window and its save said SAVED_WITH_EARLIER, "Saved as one with
  your earlier try"; since Close cancels every frozen key, no key outlives a closed window here and that message no longer
  comes. Its code stays, as every window page has it: apps/staff/app/request-key.test.ts.)
## Each device
Large screen: products beside the batches (2 : 3); tablet: 1 : 1; each part scrolls inside itself.
Phone: the products, then the product with Back (the shared `BackLink`, naming the page: "← Inventory"), each level sliding in. Stock out looks 36px on a tablet and a phone, as every touch button does (drawn 40px, it looked bigger than every other page's buttons). Every
window measured at 390×844 with no scroll.

## Answers
NOT_FOUND, NEGATIVE_VALUE, INSUFFICIENT_STOCK, INVALID_VALUE, ALREADY_CANCELLED, ALREADY_A_REVERSAL, MOVEMENT_LINKED,
BATCH_TOO_SMALL, BATCH_BUSY, OVERPAY, SUPPLIER_REMOVED, BATCH_HAS_MOVEMENTS, PRODUCT_IS_PREPARED, and the page's own QUANTITY_REQUIRED,
AMOUNT_REQUIRED and LIMIT_INVALID, plus the shared ones (NUMBER_TOO_BIG, QUANTITY_DECIMALS and SERVER_REPLACED among them, 2026-12-11: they
showed "Something went wrong"); anything else UNKNOWN. inventory.saves.test.ts follows every stock function and its helpers
in sql/rpc and fails when one can answer a code the page has no words for.
QUANTITY_WHOLE answers a fraction of a product kept in pieces, on a stock out, a batch made or a correction: "This is counted
in whole pieces. Write a whole number, like 2." (shared words; UNIT RULE, 0365). It comes from the batch tables' own rule
(fn_quantity_whole_piece), not from a function, so inventory.saves.test.ts also follows every rule on product_finish and
product_finish_movement (2026-12-18). Why: it was missed. Example: Pepsi cans (product.unit 'piece'), 1.5 taken out
(product_finish_movement.quantity), and the window said "Something went wrong".
OVERPAY and SUPPLIER_REMOVED below come only from a bought batch, which is now fixed on its invoice (supplier's page, owner
2026-12-19); the words stay here because the stock functions can still answer them.
OVERPAY also answers a return to the supplier, a batch deleted or corrected on an invoice that is paid: staff record
the supplier's refund on the invoice first (sql/RULES.md: INVOICE PAID ABOVE TOTAL RULE). Why: the invoice must never say
the supplier owes us money we never asked back.
SUPPLIER_REMOVED answers a correction, a delete or a return on a batch from a removed supplier: their invoices never change
again (sql/RULES.md: REMOVED SUPPLIER RULE). Why: a corrected batch would make money owed to a supplier no screen shows.
PRODUCT_REMOVED answers a stock out cancelled or a batch made or corrected up when the product was removed meanwhile on another
tablet (sql/RULES.md: REMOVED PRODUCT RULE, 0346). Why: the units would be in stock where no screen shows them.
