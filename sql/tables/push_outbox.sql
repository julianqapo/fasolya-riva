-- push_outbox:
-- -id
-- -id_business
-- -event
-- -ref
-- -audience
-- -id_customer
-- -created_at
-- -claimed_at
-- -sent_at
-- -sent_to
--
-- EXISTS ON:     cloud only
-- PURPOSE:       The one queue of push notifications (PUSH RULE, CLAUDE.md section 8): one row per notification waiting to
--                be sent, who gets it and which event and row it is about. Cloud triggers fill it, the hourly job adds the
--                paid-time reminders, and the cloud's push sender (cloud/functions/push-sender) sends the rows. It lives on
--                the cloud only, because push is always sent from the cloud, in both modes.
-- USED BY:       fn_reservation_order_pending_push, fn_order_status_push, fn_debt_confirmation_push (insert),
--                fn_queue_paid_time_reminders (insert), push_batch (claims), push_done (marks sent), push_later (notes the devices that have it, 0402), wake_push_sender
--                (reads whether rows wait), run_cloud_hourly_jobs (deletes old rows), fn_admin_find_alerts (reads: push_not_sent, 0385; only rows no device has yet, 0403). No login reads or
--                writes it.
-- RELATIONSHIPS:
--   business.id → push_outbox.id_business   (one-to-many)
--   push_outbox.ref → the event's own row, by event (not a foreign key: the rows live in different tables):
--     online_order    reservation_order_pending.order_group (one checkout)
--     order_done, order_cancelled   order_status.id
--     debt_question, debt_denied    debt_confirmation.id
--     debt_request                  debt_request.id (0235)
--     paid_time_ends  '<business.subscribed_until>:<days left>' (the reminder 7, 3 or 1 days before)
--   push_outbox.id_customer → customer.id (the customer who gets it; no foreign key, CUSTOMER ID RULE)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id           (bigint) row number
--   id_business  (bigint) the business the event belongs to
--   event        (varchar) online_order | order_done | order_cancelled | debt_question | debt_denied | paid_time_ends |
--                debt_request (0235: a debt staff ask the customer to confirm before the bill closes)
--   ref          (text) the event's own row (see RELATIONSHIPS)
--   audience     (varchar) who gets it: 'staff' (the business's staff who handle this event, and the owner), 'owner' (only
--                the owner), 'customer' (id_customer)
--   id_customer  (uuid, NULL unless audience = 'customer')
--   created_at   (timestamptz) when the event was queued
--   claimed_at   (timestamptz, NULL) when a sender run took it; a run that died is taken over after 2 minutes
--   sent_at      (timestamptz, NULL) when it was sent (or found no device to send to)
--   sent_to      (text[], default empty; 0402) the devices' addresses (endpoint) that already have this notification, or were
--                refused or gone, or gave no answer twice (0404), while another device of the same row must still be tried later. Written by push_later;
--                push_batch leaves them out of the row's devices on the next try. Empty for a row sent in one go.
-- TRIGGERS:      none of its own
-- FUNCTIONS:     triggers/fn_reservation_order_pending_push.sql, triggers/fn_order_status_push.sql,
--                triggers/fn_debt_confirmation_push.sql, rpc/fn_queue_paid_time_reminders.sql, rpc/push_batch.sql,
--                rpc/push_done.sql, rpc/push_later.sql, rpc/wake_push_sender.sql, rpc/run_cloud_hourly_jobs.sql
-- RULES:
--   UNIQUE (id_business, event, ref, audience): each event makes one row at most per audience, so a retried sync push or
--     a second hourly run never sends twice (PUSH RULE point 3).
--   CHECK event and audience are known ones; id_customer is given exactly for the customer audience.
--   CHECK a row is sent only after it was claimed.
--   CHECK sent_to holds no empty address (0402). No limit on how many (0403; replaced: at most 1000): it holds at most the
--     row's own devices, and a row can go to more than 1000 of them. Why: over the limit nothing could be noted, and every
--     device was sent the same notification again every 2 minutes.
--   No grant to any login and RLS on with no policy: nobody but the cloud's own jobs reads it. Why: it says which
--     customer and which business had which event.
--   May be hard-deleted: by the hourly job, rows sent (or never sendable) more than 7 days ago (SOFT-DELETE RULE). Why
--     safe: a sent notification is history nobody reads.

CREATE TABLE public.push_outbox (
  id          bigserial   NOT NULL,
  id_business bigint      NOT NULL,
  event       varchar(20) NOT NULL,
  ref         text        NOT NULL,
  audience    varchar(10) NOT NULL,
  id_customer uuid        NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  claimed_at  timestamptz NULL,
  sent_at     timestamptz NULL,
  sent_to     text[]      NOT NULL DEFAULT '{}',
  CONSTRAINT push_outbox_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT push_outbox_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT push_outbox_event_key UNIQUE (id_business, event, ref, audience),
  CONSTRAINT push_outbox_event_check CHECK (event IN ('online_order', 'order_done', 'order_cancelled', 'debt_question', 'debt_denied', 'paid_time_ends', 'debt_request')),
  CONSTRAINT push_outbox_audience_check CHECK (audience IN ('staff', 'owner', 'customer')),
  CONSTRAINT push_outbox_customer_check CHECK ((audience = 'customer') = (id_customer IS NOT NULL)),
  CONSTRAINT push_outbox_ref_check CHECK (pg_catalog.char_length(ref) BETWEEN 1 AND 100),
  CONSTRAINT push_outbox_sent_check CHECK (sent_at IS NULL OR claimed_at IS NOT NULL),
  CONSTRAINT push_outbox_sent_to_check CHECK (pg_catalog.array_position(sent_to, NULL) IS NULL)
);

-- the sender looks only at the rows still waiting, oldest first
CREATE INDEX push_outbox_waiting_idx ON public.push_outbox (created_at) WHERE sent_at IS NULL;
