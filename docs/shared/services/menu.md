# Menu service (`shared/services/menu.ts`)

What it is for: what the [Menu page](../../staff/(shared)/menu/README.md) needs from the database, as one interface
(`MenuDb`), so the page never knows whether it talks to the cloud or the shop PC (CLAUDE.md section 5).

- `sections()` — the sections (each with how many products it holds) and the base currency: the Menu page's chips.
- `list(q)` — one page of the Menu table from list_menu_products: 50 products of a section or all, sorted, searched and
  counted by the database (TABLE READ RULE), each with its section's name, whether it is locked, `onSale` and its
  `reasons` (no_price, no_cost, no_stock: fn_sale_reasons); `q.onSale` filters (true, false, or null for all); the kitchen
  cost only for those allowed (COST READ RULE).
- `load()` — (the Bill's dish picker) the sections and products still in use, the base currency (its code). Each product: section, name
  (`LocalText`), unit, made here or from stock, sold now, price (null = not sold yet), cost (made here only), stock
  left, `locked` (stock or a cost: its kind and unit can no longer change), and `onSale` from list_products_on_sale (the
  database says it, since a waiter may not read costs; owner, 2026-12-13: the Bill shows only these), and `photo`: its
  main photo's address where the file is (IMAGE SYNC RULE, as `photos()`), else none (owner, 2026-12-13: the Bill's dish
  squares). The main photos are read as their own list, since the shop PC answers at most 2 joined lists.
  `expired`: units past their expiry date (product_finish.item_left of batches whose expiry_date is before the business's
  today), for the Bill's warning. When that one read fails, the menu still opens and `expiredError` holds its code, never
  "nothing expired" (2026-12-15): the Bill then says the dates could not be read, with Try again. Why: a failed read looked
  like none expired. Example: product_finish.item_left 4, expiry_date yesterday, the read timed out, and the chicken showed no
  warning.
- `addSection`, `renameSection`, `removeSection`; `addProduct`, `updateProduct`, `removeProduct`; `setPrice`, `setCost`; `setDescription` (set_product_description; not shown in the customer app since its rows became compact, owner 2026-12-20); `setBarcode` (the code on a bought product's box: set_product_barcode, to correct or clear one saved from a supplier's paper; `list()` rows carry `barcode`, and its search finds a product by it, 0324).
  The adds take a request key (REQUEST KEY RULE). No input is a business, a staff member or a total (MINIMUM INPUT RULE).
- `UNITS` and `Unit`: piece, kg and l only (UNIT RULE, owner, 2026-12-16, 0366); the Menu page's
  unit picker offers exactly these, Piece first, and the database refuses the dead units and a
  fractional piece quantity (QUANTITY_WHOLE).
- The database holds the NAME FILLED RULE (NAME_REQUIRED) and the SECTION EMPTY RULE (SECTION_NOT_EMPTY; a product
  into a removed section: NOT_FOUND) and the REMOVED PRODUCT RULE (removing one with stock left: PRODUCT_HAS_STOCK).
- `photos(id)`, `addPhoto(id, webp)`, `removePhoto(id)` — a product's photos (product_img, read by its staff policy;
  each at its public address in the 'products' bucket, public to read since 0224: a link that never ends; on a shop PC the
  PC's own address), adding one (add_product_image → upload → mark_product_image_uploaded,
  the row taken away again if the upload fails) and removing one (delete_product_image, then the file). The photo is
  turned, cropped and coloured in the Menu page's editor, then made small (`renderEdit`, `shared/ui/photo-edit.ts`). A photo shows where its file is: the cloud once uploaded, and on a
  hybrid shop PC also while it waits to go (local_path; the PC answers the upload and mark_product_image_uploaded itself,
  shop-pc/server/src/cloud/photos.ts). One whose file is nowhere (never uploaded, no local_path) comes back `lost`, with no link. On the cloud a photo not
  uploaded yet (a hybrid shop's, still on its PC) is left out until it is, since the cloud has no file for it.
- `fullName()` — the four language keys the database needs (CHECK `name ?& en, ar, syr, ku`); an empty one is saved
  empty and shown as another filled language (`pickText`).
- `supabase/menu.ts` — reads through the staff read policies (one business, from the login), writes only through the
  functions. Tested on real rows in `supabase/menu.int.test.ts`: Riva's owner builds a section with a soup and a drink on
  the development database, prices, costs, describes and photographs them, and removes it all (NO DUMMY DATA RULE).
- Shortcut (code comment): a product with a sale but no stock or cost is not shown as locked; saving a new unit then
  answers PRODUCT_LOCKED with its own message.
