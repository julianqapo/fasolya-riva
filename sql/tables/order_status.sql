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
