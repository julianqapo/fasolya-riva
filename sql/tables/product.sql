-- product:
-- -id
-- -id_business
-- -id_menu
-- -name
-- -description
-- -is_active
-- -is_deleted
-- -deleted_at
-- -unit
-- -item_left
-- -is_prepared
-- -barcode
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Everything the business sells or keeps in stock: a dish, a drink, a room night,
--                a shirt, a clinic visit, an ingredient. A finished product (is_prepared = false)
--                has stock in batches (product_finish); a prepared one (made in the kitchen) has
--                a cost row (product_prep) and no stock.
-- USED BY:       menu page (create_product, update_product: 'manage_menu'); fn_place_order_line;
--                stock pages; get_menu (customers).
-- RELATIONSHIPS:
--   menu(id_business, id) → product(id_business, id_menu)   (many-to-one)
--   product(id_business, id) → product_price, product_prep (one-to-one); product_price_history,
--     product_img, product_finish, reservation_order, reservation_order_pending (one-to-many)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id           (bigint) row number
--   id_business  (bigint) the business
--   id_menu      (bigint) the section that prints it
--   -name (JSONB {en, ar, syr, ku})
--   -description (jsonb, NULL = none. The short line under a dish in the customer app's menu, per language:
--      {en, ar, syr, ku}, any of them, each 1 to 120 characters (product_description_check, fn_description_ok). Written
--      by the owner in the Menu page's product window (set_product_description, 0146); shown by get_menu. Why: a
--      customer chooses a dish they understand; "Mixed grill" alone does not say what is on the plate.)
--   -is_active (boolean. false = not sold right now, e.g. sold out or off the menu for today;
--               fn_place_order_line refuses it with PRODUCT_UNAVAILABLE)
--   -is_deleted (boolean, default false. soft-delete: preserves order history and references;
--               fn_place_order_line refuses a removed product with PRODUCT_UNAVAILABLE)
--   -deleted_at (timestamp, nullable. filled when is_deleted → true)
--   -unit (ENUM: 'kg', 'l', 'piece', NOT NULL; 'portion', 'tray', 'g' and 'ml' removed
--          2026-12-16 (0366): existing portion/tray rows became 'piece', gram rows 'kg' and
--          millilitre rows 'l' with every quantity and price scaled by 1000, so the same
--          amount of the same thing. The enum keeps the dead values (removing one means
--          recreating the type and every function that takes it); create_product,
--          update_product and fn_receive_lines refuse them. What ONE unit of
--          this product is. Every quantity of this product (stock, batches, movements,
--          order lines) is in this unit. The app translates the label; the database stores
--          only the code.)
--     Why: quantities are decimals (2.5, 0.75), so a number alone means nothing without
--     its unit: "2" chickpeas could be 2 kg one evening and "2000" the next if someone
--     thinks in grams. A fixed list (not free text) stops "kg", "Kg" and "kilo" from
--     becoming three different units.
--     UNIT RULE (owner, 2026-12-16): the units are piece, kilo and litre only. Piece is whole
--     numbers only, refused in the database (fn_quantity_whole_piece, QUANTITY_WHOLE); kilo and
--     litre keep fractions (1.5 kg of rice).
--     (Replaced owner 2026-11-24: a fraction was allowed for every unit, so 0.001 of a 150,000
--     phone billed as 0 and left 9.999 in stock.) Not chosen at creation means piece.
--   -item_left (NUMERIC(14,3) cache, in unit, NOT NULL, default 0. NEVER written by the app.
--               truth = SUM(product_finish.item_left) WHERE id_product = this (every batch,
--                       expired or not: EXPIRED STOCK RULE), 0 with no batch.
--               Written ONLY by fn_product_apply_item_left, which adds each batch's change.
--               A prepared product (is_prepared = true) has no batch and stays 0.
--               If the trigger fails, the daily recount (fn_reconcile_find / fn_reconcile_fix) repairs it.
--               CHECK (item_left >= 0), the same backstop as on its batches: stock never goes below
--               zero.)
--     EXPIRED STOCK RULE (closed decision): an expired batch stays in stock until staff record it
--     as written off or damaged (record_write_off, record_damage). Nothing removes it by itself;
--     if staff do nothing, it stays in the count, and it is sold like any other batch: sales
--     take the soonest expiry date first (an expired batch goes first), then batches with no
--     date, oldest purchase first (FEFO/FIFO). A sale is never refused as out of stock while
--     there are units left. The screen shows how many of the units
--     left are expired ("20 left (5 expired)": list_stock's expired_left on Inventory, and a warning under a product with
--     expired units when a waiter adds it on the Bill, owner 2026-12-15, 0350).
--     Why: the count must match the shelf; the expired cartons are physically there until someone
--     removes them, and writing them off is the moment the loss is recorded. (Replaced: the count
--     skipped expired batches by itself at midnight, which no trigger updated, so the nightly
--     check "corrected" it and raised a false alarm every night.)
--     STAFF DUTY (closed decision): an expired batch is the staff's job. The screen warns
--     about every product with expired units ("20 left (5 expired)"), and staff must destroy
--     the expired goods and record them with record_write_off on that batch as soon as they
--     see the warning. The system never skips, hides or removes an expired batch by itself.
--     Why: sales are booked on the expired batch first, so while staff leave expired goods on
--     the shelf and hand out fresh ones, the batches drift apart from the shelf. Example:
--     yogurt batch A (product_finish.item_left 10, expired) and batch B (24, fresh). Staff sell
--     5 fresh yogurts, but the sales are booked on A: A shows 5, the shelf has 10; B shows 24,
--     the shelf has 19. record_write_off(batch A, 10) is then refused (INSUFFICIENT_STOCK).
--     Writing off the expired goods at the first warning keeps it from happening.
--   -low_stock_limit (NUMERIC(14,3), in unit, NULL = no warning. LOW STOCK RULE, owner 2026-12-15, 0353: at this many left or
--     fewer the product is Low on Inventory. Set by staff per product (set_low_stock_limit), never worked out: only they
--     know how much they need. Example: 5 for rice in kg; at 5 kg left it is Low. (Replaced: the app called Low whatever was
--     under a quarter of what its live batches held, so 24 kg of a 100 kg delivery was Low and 2 kg of a 5 kg one was not.))
--   -is_prepared (whether it was something made or finished product)
--     Type: boolean.
--   -barcode (text, NULL = none. The code printed on the product's box (EAN, UPC or the supplier's own), 3 to 64 letters,
--     digits, dot, hyphen or underscore (product_barcode_format). One product per code among the products in use
--     (product_barcode_key; a removed product is never brought back, so its code is free again). Saved by scanning it on a
--     supplier's paper (fn_receive_lines, which never replaces one already there) or in the Menu page's product window
--     (set_product_barcode). Read by the New invoice window, where a scan picks the product at once (owner, 2026-12-14;
--     0323). Why on the product, not the batch: the same box carries the same code on every delivery, so the next paper's
--     scan finds it. Example: Al-Noor's water bottle 6281234567890 is scanned once; on the next invoice the scan fills
--     "Water bottle".)
-- TRIGGERS:
--   trg_product_subscription  BEFORE INSERT, skips sync pushes → triggers/fn_require_subscription_row.sql (on the cloud, a new
--                 row only for a business with paid time left: SUBSCRIPTION_EXPIRED, SUBSCRIPTION RULE, 0113)
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_product_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_product_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_product_lock_fields  BEFORE UPDATE (unit or is_prepared changes) → triggers/fn_product_lock_fields.sql
--   trg_product_removed_has_no_stock  BEFORE UPDATE WHEN is_deleted becomes true, skips sync pushes
--                               → triggers/fn_product_removed_has_no_stock.sql (PRODUCT_HAS_STOCK, 0346; PRODUCT_ON_OPEN_BILL, 0352)
--   trg_product_menu_guard  BEFORE INSERT / UPDATE OF id_menu, name, skips sync pushes → triggers/fn_product_menu_guard.sql
--                 (NAME FILLED RULE: NAME_REQUIRED; SECTION EMPTY RULE: an active product never in a removed section,
--                 SECTION_REMOVED; 0123)
-- FUNCTIONS:     rpc/create_product.sql, rpc/update_product.sql, rpc/set_product_description.sql, rpc/set_product_barcode.sql, rpc/set_low_stock_limit.sql and
--                rpc/fn_receive_lines.sql (a new product, once per paper however many lines name it, a barcode; 0323, 0374), rpc/fn_description_ok.sql (its table rule), rpc/fn_name_filled.sql (the name test), rpc/fn_name_valid.sql (its table rule), rpc/fn_place_order_line.sql (reads),
--                triggers/fn_product_apply_item_left.sql (keeps item_left), rpc/fn_reconcile_fix.sql (nightly recount, run_daily_jobs)
-- RULES:
--   CHECK item_left a real number (not NaN or ±Infinity). Why: NaN orders above every number, so it passes
--     every "> 0" check. Example: damage of NaN cans made the stock NaN, and then 50,000 cans sold from 10 (0039).
--   CHECK a prepared product has no stock (item_left = 0).
--   CHECK name has the four language keys; deleted_at set exactly when is_deleted.
--   CHECK name is exactly en, ar, syr and ku, each a text of at most 120 characters (product_name_valid_check through
--     fn_name_valid; 0239, NOT VALID: SAFE CONSTRAINT RULE, every older row repaired first). Why: the functions check it
--     since 0193, but a row written past them could save a fifth key, a list or 100,000 characters on every menu screen.
--   CHECK description empty or {en, ar, syr, ku} texts of 1 to 120 characters (0146, NOT VALID: no old row has one).
--   Its name is filled in at least one language (NAME FILLED RULE, trg_product_menu_guard, 0123). Why: a nameless
--     product is an empty line on the bill and the kitchen ticket.
--   An active product is never put in a removed section, new or moved (SECTION EMPTY RULE, trg_product_menu_guard, 0123).
--   unit and is_prepared never change once it has stock, a cost or a sale (PRODUCT_LOCKED).
--   Removed only with nothing left in stock (PRODUCT_HAS_STOCK) and on no open bill (PRODUCT_ON_OPEN_BILL), and nothing puts stock back on it afterwards (PRODUCT_REMOVED,
--     fn_product_apply_item_left): sql/RULES.md REMOVED PRODUCT RULE, 0346.
--   CHECK low_stock_limit empty or a real number above 0 (product_low_stock_limit_check, 0353; NOT VALID: the column is new).
--   CHECK barcode empty or 3 to 64 letters, digits, dot, hyphen or underscore (product_barcode_format, 0323, NOT VALID: the
--     column is new). Why: a code with spaces or a line break never matches the scanner's next read.
--   UNIQUE (id_business, barcode) among the products in use (product_barcode_key, 0323). Why: one scan must name one
--     product. Example: two products with 6281234567890 and the scan could fill either.
--   PRIMARY KEY (id_business, id)
--
--   Trigger:
--
--     trg_product_lock_fields (BEFORE UPDATE ON Product)
--       Fires: WHEN (OLD.unit IS DISTINCT FROM NEW.unit OR OLD.is_prepared IS DISTINCT FROM NEW.is_prepared)
--       LOCK BEFORE READ: FOR UPDATE on this row waits for any batch, prep cost or order line
--       being saved for it right now (their foreign keys hold it FOR KEY SHARE).
--       PERFORM 1 FROM Product WHERE id_business = NEW.id_business AND id = NEW.id FOR UPDATE;
--       IF EXISTS (SELECT 1 FROM product_finish    WHERE id_business = NEW.id_business AND id_product = NEW.id)
--       OR EXISTS (SELECT 1 FROM product_prep      WHERE id_business = NEW.id_business AND id_product = NEW.id)
--       OR EXISTS (SELECT 1 FROM reservation_order WHERE id_business = NEW.id_business AND id_product = NEW.id)
--       THEN
--         RAISE EXCEPTION 'product %.%: unit and prepared/finished cannot change once it has stock, a cost or a sale',
--           NEW.id_business, NEW.id
--           USING ERRCODE = 'check_violation',
--                 DETAIL  = json_build_object('code','PRODUCT_LOCKED','table','product','id',NEW.id)::text,
--                 HINT    = 'Create a new product and make this one inactive.';
--       END IF;
--       Why: every quantity of the product (stock, batches, movements, order lines) is in its
--       unit, and is_prepared decides whether a sale takes stock. Nothing recalculates them.
--       Example: chicken has 10 kg in stock at 12,000 IQD per kg; its unit is changed to g to
--       sell by the gram: the stock now reads 10 g, the price 12,000 per gram, and a 250 g
--       portion costs 3,000,000 IQD. A canned drink switched to "prepared" stops leaving
--       stock when sold; a dish switched to "finished" has no batch, so every sale is refused.
--       The name, menu section, price and is_active stay editable.

CREATE TABLE public.product (
  id          bigserial     NOT NULL,
  id_business bigint        NOT NULL,
  id_menu     bigint        NOT NULL,
  name        jsonb         NOT NULL,
  description jsonb,
  is_active   boolean       NOT NULL DEFAULT true,
  is_deleted  boolean       NOT NULL DEFAULT false,
  deleted_at  timestamptz   NULL,
  unit        public.product_unit NOT NULL,
  item_left   numeric(14,3) NOT NULL DEFAULT 0,
  is_prepared boolean       NOT NULL,
  barcode     text          NULL,
  low_stock_limit numeric(14,3) NULL,
  CONSTRAINT product_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_menu_fkey FOREIGN KEY (id_business, id_menu)
    REFERENCES public.menu (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_name_languages_check CHECK (name ?& ARRAY['en', 'ar', 'syr', 'ku']),
  CONSTRAINT product_name_valid_check CHECK (public.fn_name_valid(name)),
  CONSTRAINT product_description_check CHECK (public.fn_description_ok(description)),
  CONSTRAINT product_deleted_check CHECK (is_deleted = (deleted_at IS NOT NULL)),
  CONSTRAINT product_item_left_check CHECK (item_left >= 0),
  CONSTRAINT product_prepared_no_stock_check CHECK (NOT is_prepared OR item_left = 0),
  -- *_finite: a real number. NaN orders above every number, so it passes every "> 0" check (REQUEST VALIDATION RULE)
  CONSTRAINT product_item_left_finite CHECK (item_left <> 'NaN'::numeric AND item_left <> 'Infinity'::numeric AND item_left <> '-Infinity'::numeric),
  CONSTRAINT product_barcode_format CHECK (barcode IS NULL OR barcode ~ '^[0-9A-Za-z._-]{3,64}$'),
  CONSTRAINT product_low_stock_limit_check CHECK (low_stock_limit > 0 AND low_stock_limit < 'Infinity')
);
CREATE UNIQUE INDEX product_barcode_key ON public.product (id_business, barcode) WHERE barcode IS NOT NULL AND NOT is_deleted;
