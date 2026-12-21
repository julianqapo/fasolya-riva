# Menu (`apps/staff/app/(shared)/menu/`)

What it is for: the business's menu: its sections (Kitchen, Drinks…), its products and their prices. A restaurant's
first job after sign-up: nothing can be sold until a product has a price.

- Who sees it: the owner and staff with the `manage_menu` permission (every function here checks it). Business types:
  every type sells products, so it is a `(shared)` page; the restaurant lists it as "Menu" (`business-types/restaurant.ts`).
- Address: `/menu/`.
- Data: `shared/services/menu.ts` ([Menu service](../../../shared/services/menu.md)): reads `menu`, `product`,
  `product_price`, `product_prep` and the base `currency`; writes only through `create_menu`, `update_menu`,
  `create_product`, `update_product`, `set_product_price`, `set_product_prep_cost` (RPC ONLY RULE).
- Status: built; its service is tested on real rows (`shared/services/supabase/menu.int.test.ts`). The screen was last
  checked on pretend data (2026-11-27), which no longer exists: its next check runs on the development database.

## What the owner sees and does
As designed in `parked/apple-design/studio.html` (owner, 2026-11-27).
- **The top bar:** at its end, beside the `?`: the search (every section, every language, or a barcode: a scanner gun finds the product, 0324), **Menu QR**, **Sections** and
  + Product, small (the phone: Menu QR and Sections under the large title).
- **Menu QR (owner, 2026-12-11):** opens a window with the QR code of the business's own page, `go.fasolya.com/<link name>`
  (`apps/staff/app/customer-link.ts`, the same address as Settings' Copy link), the link written under it, **Copy link**
  and **Download**, which saves the code as a PNG named `<link name>-menu-qr.png`, black on white, about 800px, to print
  for the tables, the counter or the window (`shared/ui/qr-image.ts`). A customer scans it with their phone's camera and
  taps the link: the whole menu opens, with or without an account; tapping Add without one asks them to sign in, and
  nothing goes in a basket (customer app, [the place's page](../../../customer/[slug]/README.md); sql/RULES.md: LOOK
  BEFORE SIGNING IN). Every staff member may use it (no permission: it only shows the public link), and it stays usable in
  a hybrid business's view-only cloud copy, since it changes nothing. The link comes from the login's business, so it
  never waits for the menu to load. Why: a customer who only wants to look at the menu should not have to make an account
  or sit at an open bill first. Answers: none from the database; a copy that fails says to write the link down from the
  window (a plain http page, the shop PC's emergency page, has no clipboard), and a download that fails says to try again.
- **Sections:** chips under the top bar: All, then each; the chosen one orange. **Sections** in the top bar opens a window
  listing every section with how many products it holds; a tap opens one to rename it or, when it holds no product, remove
  it (the database refuses a section that is not empty: SECTION EMPTY RULE), with Back to the list; Add section at its foot
  makes a new one (owner, 2026-12-13). Why: the pencil beside the chosen chip needed two taps nobody guessed. (Replaced: a
  pencil beside the chosen chip, and Add section in the top bar.)
- **On sale or not (owner, 2026-12-13):** at the end of the chips row, All, On sale, Not on sale. The database filters and
  counts (list_menu_products' p_on_sale). A product not on sale (switched off, or missing something) has its name and money
  in grey, and lists why, one reason a line: "• No price", "• No kitchen cost" (made here), "• None in stock" (bought)
  (fn_sale_reasons). The owner's own Off switch is never a reason: it has its "Off" badge. Why: such a dish is refused at
  Send, so the Bill no longer shows it, and the owner must see what to fix. Example: Ayran is made here with no kitchen
  cost; it is missing from the Bill, and here it says "• No kitchen cost".
- **Products (large screen):** the shared Table (STRICT SCREEN RULES 18): Product, Section, Kind (made here or bought),
  Price ("No price" in raspberry until one is set), Kitchen cost, In stock, Why not on sale (its "Off" badge and its reasons); tapping a heading sorts every product by
  it, with its arrow; 50 at a time as the person scrolls; "50 of 120 products" under it. The database sorts, searches,
  counts and pages them (list_menu_products, TABLE READ RULE); the kitchen cost shows and sorts only for the owner,
  view_reports and manage_menu (COST READ RULE).
- **The chosen product (the detail column, the first until one is tapped):** its section, kind and unit, its name and
  price; its **photos** (below); its name in each of the four languages; its price and kitchen cost (made here) or what is in stock (bought);
  On sale (a switch: sold out for today in one tap); under it "Not on sale because" and the reasons, when there are any; Remove and Edit (the product window, where the price is changed too: owner, 2026-12-07, one button, since both opened the same window).
- **Photos (owner, 2026-11-27, as designed in the studio):** up to 3 square tiles, the main one marked "Main" (the one
  customers see first; the first photo added is the main one), and **+ Photo** while there are fewer than 3. + Photo
  opens a window: choose a photo from the device (or its camera); the window then becomes the **photo editor**
  (owner, 2026-12-13; the shared `PhotoEditor` in `shared/ui/components/`, also the customer's profile photo; maths in `shared/ui/photo-edit.ts`):
  - the photo in the square customers see it in (the customer menu shows photos square): drag to move it, pinch, scroll
    or slide **Zoom** (1–4×) to come closer; arrow keys and + / - do the same from a keyboard; thirds lines help place the dish;
  - **Turn left**, **Turn right**, **Mirror**, **Start over**, and **Other photo** to pick a different one;
  - **Looks** (Original, Warm, Cool, Vivid, Mono, Retro), each a small preview of this photo, or **Adjust**: Light,
    Contrast and Colour sliders.
  Why: a photo taken sideways or in a dark kitchen went on the menu as it was, and a customer saw a dish lying on its side.
  Why square: what the owner frames is exactly what customers see; a free crop would be cut again on their screen.
  What is saved is exactly what is shown: one matrix places the photo in the preview and on the canvas that is saved.
  The edit is drawn only at Save, then made at most 1280px and WebP (IMAGE SYNC RULE; the bucket refuses anything else).
  A browser whose canvas cannot apply a filter (Safari before 18) hides Looks and Adjust and keeps turn and crop. Why: a
  colour chosen there would not reach the saved photo. Only a new photo is edited; a saved one is removed and added again.
  On a wide window the square sits beside its tools, on a narrow one over them. Save photo: add_product_image builds its path, the file
  is uploaded there, mark_product_image_uploaded checks it arrived (PHOTO PATH RULE). A failed upload takes its row away
  again, so it never holds one of the 3 places. A tapped photo opens larger with **Remove photo** (red, cannot be
  undone: delete_product_image, then its file). Why: a customer chooses a dish they can see. Example: a new dish with no
  photo is passed over for the grill everyone knows.
  Answers: MAX_IMAGES (another device added the third: the photos refresh), UPLOAD_FAILED, PHOTO_REQUIRED,
  IMAGE_UNREADABLE (a file the browser cannot open, or no WebP), IMAGE_TOO_BIG, NOT_FOUND (removed on another device).
  On a hybrid business's shop PC (2026-12-01) the file is kept on the PC, which answers that it arrived; every tablet shows
  it at once, even without internet, and customers see it once the PC has sent it to the cloud (IMAGE SYNC RULE).
  **Photo lost:** a photo whose file is nowhere (it never reached the shop PC or the cloud: IMAGE_LOST) keeps its place
  with a crossed-out picture and "Photo lost"; tapped, its window says to remove it and add it again. Why: hidden, it
  would still hold one of the 3 places, and + Photo would say the product is full with only two photos in sight.
  Not yet: choosing another photo as the main one (remove the main one and add it again); the customer app shows them.
- **The product form:** name (own language first, the other three folded; at least one filled, held by the database too:
  NAME FILLED RULE), **description** (optional; not shown in the customer app since its menu rows became compact, owner 2026-12-20; at most
  120 characters in each language, own language first and the other three folded: set_product_description; an empty one
  clears it. Why: a customer choosing a dish they do not know reads one line, e.g. "with garlic sauce and pickles";
  DESCRIPTION_TOO_LONG has its own message), section, the unit it is sold by (no choice of
  kind: a product added here is always made here, with an optional cost to make one, and a line says so; a bought one is
  added only on a supplier's paper and counted by supplier bills: MENU MAKES PREPARED RULE, 0357; the window says which
  it is), its **barcode** (bought products only: the code on its box, saved from a supplier's paper or typed here; changed or cleared
  only here, since a paper never replaces one: set_product_barcode, BARCODE_INVALID, BARCODE_TAKEN; INVOICE LINES RULE),
  the price in the base currency, and Sold now. The unit is Piece, Kilogram or Litre only, chosen when the
  product is made (Piece unless staff choose another; UNIT RULE, owner, 2026-12-16, 0366: portion, tray,
  gram and millilitre are gone, and a piece quantity is whole numbers only, refused in the database).
  The unit locks once the product has stock, a cost or a sale
  (PRODUCT_LOCKED), and say so. A price can be changed but not emptied (PRICE_KEEP). Amounts are read as people type
  them, in Arabic or Persian digits too (`parseAmount`, tested): "١٥٬٠٠٠" is 15,000.
- **Save** adds or saves, then the form shows what was saved. A new product is added once per tap even when "Try
  again" sends it again, also after the window was closed and opened (REQUEST KEY RULE, 2026-12-11: opening it made a new
  key, so a product whose reply was lost was added twice); changing another product
  or section meanwhile keeps that key (2026-12-15). **Remove** asks first, in red: a removed product never comes back, but old
  bills and reports keep it; to stop selling for a while, turn off Sold now.

## Each device (THREE APPS, ONE PER SCREEN; measured, page never scrolls)
- **Large screen:** the chips and the table beside a 340px detail column; each scrolls inside itself.
- **Tablet:** the same, touch-sized; the products as one rounded list with its sort (two chips) and "50 of 120" above it.
- **Phone:** Sections under the large title and + Product in the action bar at the bottom (owner, 2026-12-06: the page's main action under the thumb, as on every phone page), the chips, the search and the list; a tap slides the
  product in as its own screen with Back.

## Answers
NAME_REQUIRED (checked before sending, and by the database), SECTION_REQUIRED, PRICE_INVALID, COST_INVALID, PRICE_KEEP
(checked before sending), SECTION_NOT_EMPTY, SECTION_REMOVED (a section removed on another device), PRODUCT_LOCKED,
PRODUCT_ON_OPEN_BILL (a product sold from stock stays while it is on an open bill, since it could not be taken off afterwards: 0352),
PRODUCT_HAS_STOCK (a product is removed only with nothing left in stock: "take it out first" in Inventory; REMOVED PRODUCT RULE,
0346. Why: its units vanished from Inventory while the supplier's invoice still counted them),
NOT_FOUND (removed on another device: the menu refreshes), NEGATIVE_VALUE, INVALID_VALUE, NO_PERMISSION,
SUBSCRIPTION_EXPIRED, STAFF_INACTIVE, TIMEOUT, OFFLINE; anything else UNKNOWN.

## Saved notes (owner, 2026-12-13: moved here from Settings)
**Notes** in the top bar opens the saved notes ("No onion") as chips, each with ✕ to remove it at once (remove_shortcut_order),
and a field with **Add note** (add_shortcut_order, 1–100 characters; a note already saved is kept once). Both need
`manage_menu`. On the Bill, a dish's note window shows them as chips; a tap adds the note to the dish, and it prints on the
kitchen's ticket. Why here: the notes belong to the dishes, and the people who keep the menu keep them.

## Not yet
Making another photo the main one (needs its own function).
