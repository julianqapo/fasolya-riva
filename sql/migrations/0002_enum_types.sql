-- 0002_enum_types
--
-- RUNS ON: both
-- WHAT:    Creates every enum type the tables use, in one place.
-- WHY:     A fixed list in the database refuses any other value (e.g. 'Cash' or 'kilo'), so the
--          same word can never be stored two ways. Each type is described in the FIELDS of the
--          tables that use it.
-- MATCHES: every sql/tables/ file that has an enum column (listed after each type).

CREATE TYPE public.sync_type AS ENUM ('cloud', 'hybrid');                         -- business
CREATE TYPE public.color_mode AS ENUM ('system', 'light', 'dark');                -- staff, customer
CREATE TYPE public.place_status AS ENUM ('available', 'not_available');           -- place
CREATE TYPE public.booking_status AS ENUM ('pending', 'arrived', 'cancelled', 'no_show');  -- booking
CREATE TYPE public.order_type AS ENUM ('on_site', 'takeaway', 'delivery');        -- reservation, reservation_order_pending, customer_order_tracking
CREATE TYPE public.discount_type AS ENUM ('amount', 'percent');                   -- reservation_discount, invoice_discount
CREATE TYPE public.reservation_transaction_type AS ENUM
  ('payment', 'refund', 'write_off', 'debt', 'debt_payment', 'debt_write_off', 'tip');  -- reservation_transaction
CREATE TYPE public.invoice_transaction_type AS ENUM ('payment', 'refund', 'write_off');  -- invoice_transaction
CREATE TYPE public.payment_method AS ENUM ('cash', 'card', 'transfer');           -- the four money ledgers
CREATE TYPE public.pending_status AS ENUM
  ('pending', 'approved', 'rejected', 'expired', 'cancelled');                    -- reservation_order_pending
CREATE TYPE public.order_step AS ENUM
  ('preparing', 'done', 'shipping', 'delivered', 'picked_up', 'cancelled');      -- customer_order_tracking, order_status
CREATE TYPE public.chat_status AS ENUM ('requested', 'accepted', 'declined');     -- customer_chat
CREATE TYPE public.log_action AS ENUM ('insert', 'update', 'delete');             -- log
CREATE TYPE public.product_unit AS ENUM ('kg', 'g', 'l', 'ml', 'piece', 'portion', 'tray');  -- product
CREATE TYPE public.batch_source AS ENUM ('purchase', 'production');               -- product_finish
CREATE TYPE public.movement_type AS ENUM
  ('sold', 'damaged', 'returned_to_supplier', 'write_off', 'consumed');           -- product_finish_movement
CREATE TYPE public.error_source AS ENUM
  ('trigger', 'cron_job', 'reconciliation', 'webhook', 'api', 'sync');           -- system_error_log
CREATE TYPE public.error_severity AS ENUM ('info', 'warning', 'critical');        -- system_error_log
CREATE TYPE public.sync_op AS ENUM ('upsert', 'delete');                          -- sync_queue
CREATE TYPE public.sync_status AS ENUM ('pending', 'in_progress', 'completed');   -- sync_queue

-- Logins read these columns, so they may use the types.
GRANT USAGE ON TYPE public.sync_type, public.color_mode, public.place_status, public.booking_status,
  public.order_type, public.discount_type, public.reservation_transaction_type,
  public.invoice_transaction_type, public.payment_method, public.pending_status, public.order_step,
  public.chat_status, public.log_action, public.product_unit, public.batch_source,
  public.movement_type, public.error_source, public.error_severity, public.sync_op,
  public.sync_status
  TO authenticated, fasolya_api, fasolya_sync_apply;
