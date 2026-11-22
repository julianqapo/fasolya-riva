-- customer_order_tracking:
-- -id
-- -id_business
-- -id_reservation
-- -order_type
-- -status
-- -id_customer
-- -delivery_phone
-- -delivery_address
--
-- EXISTS ON:     both, synced
-- PURPOSE:       A delivery or takeaway order from the customer app, after staff approved it:
--                where it is (preparing → done → shipping → delivered / picked_up, or cancelled),
--                and the phone and address the customer gave, copied as text.
-- USED BY:       online orders page (set_order_status, cancel_online_order: 'online_orders');
--                close_bill (finishes it); the customer app (list_my_orders, Realtime).
-- RELATIONSHIPS:
--   reservation(id_business, id) → customer_order_tracking(id_business, id_reservation)   (one-to-one)
--   customer_order_tracking(id_business, id) → order_status(id_business, id_customer_order_tracking)
-- FIELDS:
--   id                (bigint) row number
--   id_business       (bigint) the business
--   id_reservation    (bigint) the order's bill
--   order_type        (order_type) 'takeaway' or 'delivery' only
--   status            (order_step) the latest order_status row; NULL until the first ('preparing');
--                     written only by trg_order_status_update_cache
--   id_customer       (uuid) the app customer who ordered; NO FOREIGN KEY (CUSTOMER ID RULE)
--   delivery_phone    (varchar(30)) the phone to call, copied text; '[erased]' after account deletion
--   delivery_address  (text) the address, copied text; '[erased]' after account deletion
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_customer_order_tracking_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_customer_order_tracking_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/approve_online_order.sql (creates it), rpc/set_order_status.sql,
--                rpc/cancel_online_order.sql, rpc/close_bill.sql, rpc/erase_customer_delivery_data.sql,
--                rpc/list_my_orders.sql
-- RULES:
--   UNIQUE (id_business, id_reservation): one tracking row per bill (decided 2026-11-22).
--   CHECK order_type is not 'on_site'; a delivery has a phone and an address.
--   No default on status. Why: the first 'preparing' step would otherwise count as preparing →
--     preparing and be refused.
--   Never hard-deleted (the business's own record).

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| #who ordered the food
--| customer_order_tracking:   (DEFINED IN sql/tables/customer_order_tracking.sql)
--| -id
--| -id_business
--| -id_reservation
--| -order_type (ENUM: 'delivery', 'takeaway')
--| -status (ENUM: 'preparing', 'done', 'shipping', 'delivered', 'picked_up', 'cancelled'). the current status, updated by a trigger when a new order_status row is added. NULL, with NO default, until the first order_status row ('preparing') is added.)
--|   -- Why no default: trg_order_status_validate_transition treats an empty status as "no status
--|   -- yet" and allows only 'preparing' first. With a default of 'preparing', adding the first
--|   -- 'preparing' would count as preparing → preparing and be refused, so every delivery and
--|   -- takeaway approval would fail.
--| -id_customer (uuid, Customer.id of the Customer who placed the online order. NO FOREIGN KEY, see CUSTOMER ID RULE.)
--|   -- Not nullable: online orders are always placed by a registered customer.
--|   -- No foreign key on purpose: Customer exists only on the cloud, so a foreign key would make every local insert that fills it fail (CUSTOMER ID RULE).
--| -delivery_phone    (varchar, nullable. The phone to call. Copied at approval from the pending
--|                     row's delivery_phone (itself copied from customer_contact at checkout),
--|                     passed in by the server as p_delivery_phone. Required for delivery.)
--| -delivery_address  (text, nullable. The delivery address. Copied at approval from the pending
--|                     row's delivery_address (itself copied from customer_location at checkout),
--|                     passed in by the server as p_delivery_address. Required for delivery.)
--|   -- Nullable: only delivery orders need them; takeaway does not (see CHECK below).
--|   -- Why text and not ids (customer_contact.id / customer_location.id): those rows live
--|   -- only on the cloud, so the local server could never read them and the ticket printed
--|   -- by the local printer would have no address or phone, above all when the internet is
--|   -- down. A copy also keeps history right: if the customer later edits or deletes a
--|   -- saved address, this order still shows where it was actually delivered (until the
--|   -- customer deletes their account: then it becomes '[erased]', CUSTOMER ACCOUNT DELETION
--|   -- RULE). Approval
--|   -- already needs internet (the pending order is on the cloud), so the text is always
--|   -- available at that moment.
--|
--| PRIMARY KEY (id_business, id)
--| UNIQUE (id_business, id_reservation)
--|   -- one tracking row per bill: close_bill and cancel_online_order read "the" tracking row of a
--|   -- bill, so a second one would never be finished and the customer's app would show it forever.
--|
--| CHECK (
--|   order_type = 'takeaway'
--|   OR (order_type = 'delivery' AND delivery_phone IS NOT NULL AND delivery_address IS NOT NULL)
--| )
--|

CREATE TABLE public.customer_order_tracking (
  id               bigserial   NOT NULL,
  id_business      bigint      NOT NULL,
  id_reservation   bigint      NOT NULL,
  order_type       public.order_type NOT NULL,
  status           public.order_step NULL,
  id_customer      uuid        NOT NULL,
  delivery_phone   varchar(30) NULL,
  delivery_address text        NULL,
  CONSTRAINT customer_order_tracking_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT customer_order_tracking_bill_key UNIQUE (id_business, id_reservation),
  CONSTRAINT customer_order_tracking_bill_fkey FOREIGN KEY (id_business, id_reservation)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_order_tracking_type_check CHECK (order_type <> 'on_site'),
  CONSTRAINT customer_order_tracking_delivery_check CHECK (
    order_type = 'takeaway' OR (delivery_phone IS NOT NULL AND delivery_address IS NOT NULL))
);

CREATE INDEX customer_order_tracking_customer_idx ON public.customer_order_tracking (id_customer);
