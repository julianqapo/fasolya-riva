-- product_finish:
-- -id
-- -id_business
-- -id_product
-- -source
-- -id_invoice
-- -quantity
-- -item_left
-- -cost
-- -cost_base
-- -expiry_date
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       One stock batch of a finished product: bought from a supplier on an invoice
--                ('purchase') or made in-house ('production'). Sales take from batches in FEFO /
--                FIFO order; every unit that leaves gets a movement row saying why.
-- USED BY:       stock pages (receive_stock, correct_batch: 'receive_stock'; damage, write-off,
--                consumption, return: 'stock_loss'); place_order_line (FEFO, FOR UPDATE).
-- RELATIONSHIPS:
--   product(id_business, id) → product_finish(id_business, id_product)   (one-to-many)
--   invoice(id_business, id) → product_finish(id_business, id_invoice)   (one-to-many)
--   product_finish(id_business, id) → product_finish_movement, reservation_order
--     (id_business, id_product_finish)   (one-to-many)
-- FIELDS:
--   id           (bigint) row number
--   id_business  (bigint) the business
--   id_product   (bigint) the product; never changes
--   source       (batch_source: purchase | production); never changes
--   id_invoice   (bigint) required for 'purchase', NULL for 'production'; never changes
--   quantity     (numeric(14,3)) batch size in Product.unit; changed only by correct_batch
--   item_left    (numeric(14,3)) quantity minus its movements; written only by its triggers
--   cost         (bigint) per unit: invoice currency (purchase) or base (production); changed
--                only by correct_batch
--   cost_base    (bigint) per unit in base currency, set by fn_product_finish_set_cost_base
--   expiry_date  (date) may be corrected; changes which batch sells first, never the count
--   created_at   (timestamptz) FIFO order for batches without an expiry date
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_product_finish_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_product_finish_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_product_finish_init_item_left_insert / _update  BEFORE INSERT / BEFORE UPDATE OF quantity
--                                       → triggers/fn_product_finish_init_item_left.sql
--   trg_product_finish_set_cost_base_insert / _update   BEFORE INSERT / BEFORE UPDATE OF cost
--                                       → triggers/fn_product_finish_set_cost_base.sql
--   trg_product_finish_lock_fields      BEFORE UPDATE → triggers/fn_product_finish_lock_fields.sql
--   trg_product_finish_block_delete     BEFORE DELETE → triggers/fn_product_finish_block_delete.sql
--   trg_product_finish_item_left_insert / _delete / _update  AFTER … → triggers/fn_product_apply_item_left.sql
--   trg_product_finish_invoice_insert / _delete / _update     AFTER … → triggers/fn_invoice_apply_stock.sql (A, C)
-- FUNCTIONS:     rpc/receive_stock.sql, rpc/correct_batch.sql, rpc/delete_unused_batch.sql,
--                rpc/place_order_line.sql, rpc/record_damage.sql (and the other stock functions)
-- RULES:
--   CHECK purchase ⇔ id_invoice set.
--   CHECK quantity > 0, item_left >= 0 (stock never below zero), cost >= 0.
--   May be hard-deleted only while it has no movement (a typing mistake; SOFT-DELETE RULE).
--   INDEX for FEFO: (id_business, id_product, expiry_date, created_at, id).

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| No need to have a discount table for this because it already have a cost field which we can use to specify the price after the discount. And if we want to compare the prices between different supplier, we don't need the discount amount, because one could offer huge discount but the price still more expensive than other supplier
--| product_finish  (one row per batch. batch is either purchased from supplier or produced internally):   (DEFINED IN sql/tables/product_finish.sql)
--| -id
--| -id_business
--| -id_product
--| -source (ENUM: 'purchase', 'production')
--|   # 'purchase'   → came from a supplier invoice, id_invoice is required
--|   # 'production' → made internally via product_prep, id_invoice is NULL
--| -id_invoice (nullable. required when source='purchase', NULL when source='production')
--| -quantity      (NUMERIC(14,3), > 0, in Product.unit. batch size as received. Changed only by correct_batch
--|                 (trg_product_finish_lock_fields, BATCH CORRECTION RULE))
--|   -- Why decimal: stock such as chickpeas or oil is bought and used in fractions
--|   -- (12.5 kg, 0.75 l), and end-of-day consumption is an estimate like 2.5 kg.
--| -item_left     (NUMERIC(14,3) cache, in Product.unit. NEVER written by the app.
--|                 truth = quantity − SUM(product_finish_movement.quantity)
--|                         WHERE id_product_finish = this.
--|                 Written ONLY by two triggers:
--|                   - trg_product_finish_init_item_left (BEFORE INSERT) sets
--|                     item_left = quantity on new batch creation, and (BEFORE UPDATE
--|                     when correct_batch changes quantity) item_left = new quantity
--|                     − SUM(product_finish_movement.quantity)
--|                   - fn_product_finish_apply_movement (AFTER INSERT/UPDATE/DELETE
--|                     on product_finish_movement) recomputes on every movement
--|                 Also constrained by CHECK (item_left >= 0).)
--| -cost      (NATIVE currency, smallest unit, for ONE Product.unit. Changed only by correct_batch
--|             (trg_product_finish_lock_fields, BATCH CORRECTION RULE).
--|             source='purchase'   → INVOICE currency (matches Invoice.total unit)
--|             source='production' → BASE currency (no invoice exists)
--|             The app enters it in the currency the supplier billed / the base
--|             currency for in-house production. 0 or more: CHECK (cost >= 0) below.)
--| -cost_base (BASE currency, smallest unit. Never written by the app (trg_product_finish_lock_fields).
--|             source='purchase'   → fn_to_base(cost, invoice.exchange_rate,
--|                                   invoice_currency.decimal_places, base_decimal_places)
--|                                   (MONEY MATH RULE: exact decimals, rounded half away from zero)
--|             source='production' → = cost (already base smallest units)
--|             Written ONLY by fn_product_finish_set_cost_base (BEFORE INSERT, and BEFORE UPDATE
--|             when correct_batch changes cost).
--|             Consumed by reservation_order.price_buy and Invoice.total_base.)
--| -expiry_date (date, nullable. Can be corrected after saving; it changes which batch
--|               sales take first, never the stock count (product.item_left).)
--|
--|
--| PRIMARY KEY (id_business, id)
--|
--| CHECK (
--|   (source = 'purchase'   AND id_invoice IS NOT NULL)
--|   OR
--|   (source = 'production' AND id_invoice IS NULL)
--| )
--|
--| CHECK (cost >= 0)
--|   -- Why: a negative cost lowers what the supplier's invoice says is owed and makes every
--|   -- sale from the batch show fake profit. Example: 24 cans received at -5,000 instead of
--|   -- 5,000: the invoice shows 240,000 less owed than it should, and each can sold shows
--|   -- 10,000 more profit than it made. receive_stock and correct_batch refuse it first; this is the backstop.
--|
--| CHECK (item_left >= 0)
--|   -- Belt-and-suspenders. The actual guard runs inside
--|   -- fn_product_finish_apply_movement (which raises with a specific
--|   -- message BEFORE attempting the UPDATE, so the caller gets a
--|   -- readable error rather than a generic 'check_violation'). This
--|   -- CHECK catches any path that somehow bypasses that trigger
--|   -- (ALTER TABLE ... DISABLE TRIGGER by a superuser, a future
--|   -- migration, etc.) — inventory going negative is never correct.
--|
--| Trigger:
--|
--|   trg_product_finish_block_delete (BEFORE DELETE ON product_finish)
--|     IF EXISTS (SELECT 1 FROM product_finish_movement
--|                WHERE id_business = OLD.id_business
--|                  AND id_product_finish = OLD.id)
--|     THEN
--|        RAISE EXCEPTION
--|          'cannot delete product_finish %.%: % movement row(s) reference it',
--|          OLD.id_business, OLD.id,
--|          (SELECT COUNT(*) FROM product_finish_movement
--|           WHERE id_business = OLD.id_business AND id_product_finish = OLD.id)
--|          USING ERRCODE = 'check_violation',
--|                HINT    = 'Batches with movements are historical. Adjust item_left via a reversal movement instead.';
--|     END IF;
--|
--|   trg_product_finish_lock_fields (BEFORE UPDATE ON product_finish)
--|     Fires: WHEN (OLD.id_product IS DISTINCT FROM NEW.id_product
--|                  OR OLD.source     IS DISTINCT FROM NEW.source
--|                  OR OLD.id_invoice IS DISTINCT FROM NEW.id_invoice
--|                  OR OLD.quantity   IS DISTINCT FROM NEW.quantity
--|                  OR OLD.cost       IS DISTINCT FROM NEW.cost
--|                  OR OLD.cost_base  IS DISTINCT FROM NEW.cost_base)
--|     -- Exception: quantity and cost (and cost_base, from its trigger) may change while
--|     -- correct_batch runs: current_setting('app.correct_batch', true) = 'on'. product, source
--|     -- and invoice never change.
--|     -- Why a transaction-only flag is safe: only correct_batch sets it, and a login that sets
--|     -- it itself still cannot UPDATE any table (RPC ONLY RULE).
--|     RAISE EXCEPTION
--|       'batch %.%: product, source and invoice cannot change after it is saved; quantity and cost only through correct_batch',
--|       NEW.id_business, NEW.id
--|       USING ERRCODE = 'check_violation',
--|             DETAIL  = json_build_object('code','BATCH_LOCKED','table','product_finish','id',NEW.id)::text,
--|             HINT    = 'Use correct_batch for a wrong quantity or cost; delete and enter again for a wrong invoice or product.';
--|     -- item_left (its triggers) and expiry_date stay changeable: correcting a date is normal;
--|     -- it changes which batches can be sold, not the stock count (EXPIRED STOCK RULE).
--|     -- Why: item_left is recalculated only when stock moves, and cost_base only when the
--|     -- batch is saved, so an edit would leave them wrong. Example: 10 kg of chickpeas typed
--|     -- as 100 kg, 5 kg sold, then edited to 10 kg: the batch would still show 95 kg left
--|     -- and the system would sell chickpeas that do not exist. That is why the only way to
--|     -- change quantity or cost is correct_batch, whose triggers recompute item_left and
--|     -- cost_base (BATCH CORRECTION RULE). A batch on the wrong invoice or product is fixed by
--|     -- deleting it while it has no movement (trg_product_finish_block_delete) and entering
--|     -- it again.
--|
--|   TRIGGER CONDITION RULE (closed decision): a trigger's WHEN condition may mention OLD only
--|   on a trigger that fires for UPDATE or DELETE alone, and NEW only on one that fires for
--|   INSERT or UPDATE alone; Postgres refuses anything else ("INSERT trigger's WHEN condition
--|   cannot reference OLD values"). A trigger that needs a condition on more than one event is
--|   written as one trigger per event, calling the same function.
--|   Why: an insert has no old row and a delete has no new row, so the migration that creates
--|   such a trigger fails and nothing can be built. (Replaced: trg_product_finish_init_item_left
--|   and fn_invoice_apply_stock Trigger A were each one trigger with such a condition.)
--|
--| Triggers (two, both BEFORE INSERT and BEFORE UPDATE by correct_batch, no ordering dependency):
--|
--|   trg_product_finish_init_item_left — two triggers, one function (TRIGGER CONDITION RULE):
--|     trg_product_finish_init_item_left_insert: BEFORE INSERT ON product_finish FOR EACH ROW
--|     trg_product_finish_init_item_left_update: BEFORE UPDATE OF quantity ON product_finish
--|       FOR EACH ROW WHEN (OLD.quantity IS DISTINCT FROM NEW.quantity) (only correct_batch)
--|     On INSERT: first, if the batch's product is made in the kitchen (Product.is_prepared =
--|                true), RAISE with DETAIL code PRODUCT_IS_PREPARED and save nothing: a prepared
--|                dish has no stock (receive_stock refuses it first). Then
--|                NEW.item_left := NEW.quantity;
--|     On UPDATE: NEW.item_left := NEW.quantity − COALESCE(SUM(quantity), 0)
--|                FROM product_finish_movement
--|                WHERE id_business = NEW.id_business AND id_product_finish = NEW.id;
--|                -- the batch row is already locked by correct_batch, so no movement can
--|                -- be added meanwhile (LOCK BEFORE READ); a result below 0 fails
--|                -- CHECK (item_left >= 0), correct_batch refuses it first (BATCH_TOO_SMALL).
--|     -- A new batch starts with full stock. Without this, FEFO
--|     -- (WHERE item_left > 0) sees NULL and skips every batch — every
--|     -- order would fail with 'insufficient stock' on the first call
--|     -- after receiving a delivery. This is the same truth defined by
--|     -- the column comment: item_left = quantity − SUM(movements).
--|
--|   fn_product_finish_set_cost_base (BEFORE INSERT ON product_finish, and BEFORE UPDATE
--|                                    WHEN (OLD.cost IS DISTINCT FROM NEW.cost): only correct_batch)
--|     -- On UPDATE it converts with the same saved invoice.exchange_rate as at insert, so a
--|     -- corrected batch costs exactly what it would have cost if typed right the first time.
--|     PERFORM 1 FROM Business WHERE id = NEW.id_business FOR KEY SHARE;   -- BASE CURRENCY LOCK
--|     IF NEW.source = 'purchase' THEN
--|       -- Fetch invoice currency, base currency, and invoice's locked rate.
--|       SELECT i.exchange_rate, ci.decimal_places, cb.decimal_places
--|         INTO v_rate, v_inv_dec, v_base_dec
--|         FROM Invoice i
--|         JOIN currency ci ON ci.id_business = i.id_business AND ci.id = i.id_currency
--|         JOIN currency cb ON cb.id_business = i.id_business AND cb.is_base = true
--|         WHERE i.id_business = NEW.id_business AND i.id = NEW.id_invoice;
--|       -- Convert INVOICE smallest units → BASE smallest units:
--|       --   invoice_major = cost / 10^inv_dec
--|       --   base_major    = invoice_major × rate
--|       --   base_minor    = base_major × 10^base_dec
--|       NEW.cost_base := fn_to_base(NEW.cost, v_rate, v_inv_dec, v_base_dec);   -- MONEY MATH RULE
--|     ELSE  -- production
--|       NEW.cost_base := NEW.cost;   -- already base smallest units
--|     END IF;

CREATE TABLE public.product_finish (
  id          bigserial     NOT NULL,
  id_business bigint        NOT NULL,
  id_product  bigint        NOT NULL,
  source      public.batch_source NOT NULL,
  id_invoice  bigint        NULL,
  quantity    numeric(14,3) NOT NULL,
  item_left   numeric(14,3) NOT NULL,
  cost        bigint        NOT NULL,
  cost_base   bigint        NOT NULL,
  expiry_date date          NULL,
  created_at  timestamptz   NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT product_finish_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT product_finish_product_fkey FOREIGN KEY (id_business, id_product)
    REFERENCES public.product (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_invoice_fkey FOREIGN KEY (id_business, id_invoice)
    REFERENCES public.invoice (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT product_finish_source_check CHECK ((source = 'purchase') = (id_invoice IS NOT NULL)),
  CONSTRAINT product_finish_quantity_check CHECK (quantity > 0),
  CONSTRAINT product_finish_item_left_check CHECK (item_left >= 0),
  CONSTRAINT product_finish_cost_check CHECK (cost >= 0)
);

CREATE INDEX product_finish_fefo_idx
  ON public.product_finish (id_business, id_product, expiry_date, created_at, id);
CREATE INDEX product_finish_invoice_idx ON public.product_finish (id_business, id_invoice);
