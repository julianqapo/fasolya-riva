# Menu (`apps/staff/app/(shared)/menu/`)

What it is for: the business's menu: its sections (Kitchen, Drinks…), its products and their prices. A restaurant's
first job after sign-up: nothing can be sold until a product has a price.

- Who sees it: the owner and staff with the `manage_menu` permission (every function here checks it). Business types:
  every type sells products, so it is a `(shared)` page; the restaurant lists it as "Menu" (`business-types/restaurant.ts`).
- Address: `/menu/`.
- Data: `shared/services/menu.ts` ([Menu service](../../../shared/services/menu.md)): reads `menu`, `product`,
  `product_price`, `product_prep` and the base `currency`; writes only through `create_menu`, `update_menu`,
  `create_product`, `update_product`, `set_product_price`, `set_product_prep_cost` (RPC ONLY RULE).
- Status: built and checked on pretend data (`npm run dev:staff:mock`, port 3101); on the development database once the
  owner can log in (the Supabase adapter is written, not yet tried against it).

## What the owner sees and does
- **Sections:** pick one to see its products, with how many each holds. Add a section (a name, in the owner's language
  first and the other three when asked). The pencil beside the products' title renames the open section; Remove works
  only when the section holds no product: the page turns it off, and the database refuses it too, whatever writes it
  (SECTION EMPTY RULE, 0123: SECTION_NOT_EMPTY).
- **Products:** each row shows the name (a long name wraps, never cut), its unit and, for stock, how many are left,
  the price (or "No price": not sold yet), and a **Sold now** switch: one tap marks it sold out for today, or back.
  The search looks in every section.
- **The product form:** name (own language first, the other three folded; at least one filled, held by the database too:
  NAME FILLED RULE), section, **Made here** (a dish: no stock,
  an optional cost to make one) or **From stock** (bought ready: counted by supplier bills), the unit it is sold by,
  the price in the base currency, and Sold now. Kind and unit lock once the product has stock, a cost or a sale
  (PRODUCT_LOCKED), and say so. A price can be changed but not emptied (PRICE_KEEP). Amounts are read as people type
  them, in Arabic or Persian digits too (`parseAmount`, tested): "١٥٬٠٠٠" is 15,000.
- **Save** adds or saves, then the form shows what was saved. A new product is added once per tap even when "Try
  again" sends it again (REQUEST KEY RULE). **Remove** asks first, in red: a removed product never comes back, but old
  bills and reports keep it; to stop selling for a while, turn off Sold now.

## Each device (THREE APPS, ONE PER SCREEN; measured, page never scrolls)
- **Large screen:** the products as cards across the whole width, scrolling inside their part; a product, new or
  changed, opens in its window (ADD AND CHANGE IN A WINDOW, owner 2026-11-27), Save always in view.
- **Every size:** the sections as a segmented switch in the top bar, the open one raised in white, "+" adds one;
  the products as white cards on the page's grey, with their kind in a ring, the switch and the price.
- **Tablet:** the same, touch-sized; the product window opens over the cards.
- **Phone:** the products two cards to a row with their switch under the thumb, Add product in the
  bottom bar; a product opens as a sheet from the bottom with Save under the thumb.
Measured with a product open at 1920×1080, 1440×900, 1366×600, 1280×800, 1180×820, 820×1180, 390×844 and 360×600,
in English and Arabic, light and dark: the page's height equals the window, nothing past the bottom, nothing cut.

## Answers
NAME_REQUIRED (checked before sending, and by the database), SECTION_REQUIRED, PRICE_INVALID, COST_INVALID, PRICE_KEEP
(checked before sending), SECTION_NOT_EMPTY, SECTION_REMOVED (a section removed on another device), PRODUCT_LOCKED,
NOT_FOUND (removed on another device: the menu refreshes), NEGATIVE_VALUE, INVALID_VALUE, NO_PERMISSION,
SUBSCRIPTION_EXPIRED, STAFF_INACTIVE, TIMEOUT, OFFLINE; anything else UNKNOWN.

## Not yet
Product photos (`product_img`, add_product_image) and saved notes (`shortcut_order`) come next on this page.
