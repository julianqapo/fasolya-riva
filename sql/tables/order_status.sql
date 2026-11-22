-- order_status:
-- -id
-- -id_business
-- -id_customer_order_tracking
-- -status
-- -cancel_reason
-- -created_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Each step of a delivery or takeaway order, in order. Append-only: a step is
--                never edited, only a new one added (decided 2026-11-22). The newest step is
--                copied onto customer_order_tracking.status.
-- USED BY:       set_order_status, cancel_online_order, approve_online_order (first step),
--                close_bill (last steps); push notifications; the customer app (Realtime).
-- RELATIONSHIPS:
--   customer_order_tracking(id_business, id) → order_status(id_business, id_customer_order_tracking)
-- FIELDS:
--   id                          (bigint) row number
--   id_business                 (bigint) the business
--   id_customer_order_tracking  (bigint) the order
--   status                      (order_step: preparing | done | shipping | delivered | picked_up | cancelled)
--   cancel_reason               (text) required for 'cancelled', shown to the customer
--   created_at                  (timestamptz) when the step happened
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_order_status_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_order_status_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
--   trg_order_status_validate_transition  BEFORE INSERT → triggers/fn_order_status_validate_transition.sql
--   trg_order_status_update_cache         AFTER INSERT → triggers/fn_order_status_update_cache.sql
--   trg_order_status_immutable            BEFORE UPDATE OR DELETE → triggers/fn_raise_immutable.sql
-- FUNCTIONS:     rpc/set_order_status.sql, rpc/cancel_online_order.sql, rpc/approve_online_order.sql,
--                rpc/close_bill.sql
-- RULES:
--   CHECK a cancellation always has a reason, and other steps never do.
--   Only the next valid step is accepted (STATUS_ALREADY_CHANGED).
--   Append-only (fn_raise_immutable).

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| order_status:   (DEFINED IN sql/tables/order_status.sql)
--| -id
--| -id_business
--| -id_customer_order_tracking
--| -status (ENUM: 'preparing', 'done', 'shipping', 'delivered', 'picked_up', 'cancelled')
--| -cancel_reason (text, nullable. Required when status = 'cancelled'; shown to the customer,
--|                 e.g. "Sorry, we ran out of dough". Written by cancel_online_order.)
--| -created_at
--|   -- No updated_at: a step is never edited (append-only, Ledger immutability guards).
--|   -- (Replaced: an updated_at column.)
--|
--| PRIMARY KEY (id_business, id)
--| CHECK ((status = 'cancelled') = (cancel_reason IS NOT NULL))
--|   -- a cancellation always says why; other steps never carry a reason
--|
--| UPDATE and DELETE are blocked by trg_order_status_immutable → fn_raise_immutable.
--|
--| Triggers:
--|
--|   trg_order_status_validate_transition (BEFORE INSERT ON order_status)
--|     Fires: BEFORE INSERT FOR EACH ROW
--|     -- LOCK the parent tracking row, then read its current status and order_type.
--|     SELECT status, order_type
--|       INTO v_curr, v_type
--|       FROM customer_order_tracking
--|      WHERE id_business = NEW.id_business
--|        AND id          = NEW.id_customer_order_tracking
--|        FOR UPDATE;
--|     IF NOT FOUND THEN
--|       RAISE EXCEPTION 'order tracking %.% not found', NEW.id_business, NEW.id_customer_order_tracking
--|         USING ERRCODE = 'check_violation',
--|               DETAIL  = json_build_object('code','NOT_FOUND','table','customer_order_tracking','id',NEW.id_customer_order_tracking)::text;
--|     END IF;
--|     -- Why: a missing tracking row also leaves v_curr empty, which would otherwise read as
--|     -- "no status yet" (BUSINESS ISOLATION RULE, point 4).
--|     -- Why FOR UPDATE: without the lock, two staff tapping at the same second both read
--|     -- 'preparing' and both pass: two 'done' rows and two "your order is ready" pushes, or
--|     -- an order that is both 'done' and 'cancelled'. With the lock the second tap waits a
--|     -- few milliseconds, reads the new status and is refused (STATUS_ALREADY_CHANGED).
--|     -- The business lock (fn_block_on_lockdown) already runs the writes of one business one
--|     -- at a time; this row lock stays anyway, because every trigger must be correct on its
--|     -- own (LOCK BEFORE READ RULE).
--|
--|     IF v_curr IS NULL THEN
--|       -- first ever status for this tracking row
--|       IF NEW.status <> 'preparing' THEN
--|         RAISE EXCEPTION
--|           'first order_status must be preparing, got %',
--|           NEW.status
--|           USING ERRCODE = 'check_violation';
--|       END IF;
--|     ELSE
--|       -- Validate the transition against the state machine
--|       IF NOT (
--|              (v_curr = 'preparing' AND NEW.status = 'done')
--|           OR (v_curr = 'done'      AND NEW.status = 'shipping'  AND v_type = 'delivery')
--|           OR (v_curr = 'done'      AND NEW.status = 'picked_up' AND v_type = 'takeaway')
--|           OR (v_curr = 'shipping'  AND NEW.status = 'delivered' AND v_type = 'delivery')
--|           OR (v_curr IN ('preparing', 'done') AND NEW.status = 'cancelled')
--|          )
--|       THEN
--|         RAISE EXCEPTION
--|           'invalid order_status transition % -> % for order_type %',
--|           v_curr, NEW.status, v_type
--|           USING ERRCODE = 'check_violation',
--|                 DETAIL  = json_build_object('code','STATUS_ALREADY_CHANGED',
--|                             'table','customer_order_tracking','id',NEW.id_customer_order_tracking)::text;
--|         -- The app shows: "This order was just updated by someone else; it is now <v_curr>",
--|         -- and refreshes the screen.
--|       END IF;
--|     END IF;
--|
--|   trg_order_status_update_cache (AFTER INSERT ON order_status)
--|     Fires: AFTER INSERT FOR EACH ROW
--|     UPDATE customer_order_tracking
--|        SET status = NEW.status
--|      WHERE id_business = NEW.id_business
--|        AND id          = NEW.id_customer_order_tracking;
--|     -- customer_order_tracking.status is now a cache of the latest
--|     -- order_status row. The transition guard above guarantees this row
--|     -- is one step ahead of the previous state.
--|
--|   customer_order_tracking.status is therefore written ONLY by
--|   trg_order_status_update_cache. No function or app code writes it.
--|
--|
--|

CREATE TABLE public.order_status (
  id                         bigserial   NOT NULL,
  id_business                bigint      NOT NULL,
  id_customer_order_tracking bigint      NOT NULL,
  status                     public.order_step NOT NULL,
  cancel_reason              text        NULL,
  created_at                 timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT order_status_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT order_status_tracking_fkey FOREIGN KEY (id_business, id_customer_order_tracking)
    REFERENCES public.customer_order_tracking (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT order_status_reason_check CHECK ((status = 'cancelled') = (cancel_reason IS NOT NULL))
);

CREATE INDEX order_status_tracking_idx ON public.order_status (id_business, id_customer_order_tracking);
