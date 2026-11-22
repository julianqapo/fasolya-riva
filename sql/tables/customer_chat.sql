-- customer_chat:
-- -id
-- -id_business
-- -id_customer_requester
-- -id_customer_receiver
-- -id_reservation_requester
-- -id_reservation_receiver
-- -status
-- -created_at
-- -answered_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       A one-to-one chat between two customers seated in the same restaurant. It starts
--                as a request the other person accepts or declines, and is deleted for both as
--                soon as either one leaves (CUSTOMER CHAT RULE). No business can read it.
-- USED BY:       request_chat, answer_chat, send_chat_message, block_customer, fn_discharge_join_row.
-- RELATIONSHIPS:
--   customer_chat(id_business, id) → customer_chat_message(id_business, id_customer_chat)
--   reservation(id_business, id) → customer_chat(id_business, id_reservation_requester / _receiver)
-- FIELDS:
--   id                        (bigint) row number
--   id_business               (bigint) the restaurant
--   id_customer_requester     (uuid) who asked (= auth.uid())
--   id_customer_receiver      (uuid) who was asked
--   id_reservation_requester  (bigint) the requester's open bill at the time
--   id_reservation_receiver   (bigint) the receiver's open bill at the time
--   status                    (chat_status: requested | accepted | declined)
--   created_at                (timestamptz)
--   answered_at               (timestamptz) when accepted or declined
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/request_chat.sql, rpc/answer_chat.sql, rpc/send_chat_message.sql,
--                rpc/block_customer.sql, rpc/fn_discharge_join_row.sql
-- RULES:
--   CHECK requester <> receiver; answered_at set exactly when answered.
--   UNIQUE pair per restaurant (whoever asked first); a declined row stays until the visit ends,
--     which blocks asking again that evening.
--   No foreign keys to customer on the uuid columns, as the DESIGN NOTES below say.
--   FKs to reservation ON DELETE RESTRICT (bills are never deleted).
--   May be hard-deleted when either person leaves or one blocks the other.
--   RLS: only the two participants read it. No staff policy.

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| customer_chat:   (DEFINED IN sql/tables/customer_chat.sql)
--| -id
--| -id_business
--| -id_customer_requester   (uuid. Who asked. = auth.uid() of the caller.)
--| -id_customer_receiver    (uuid. Who was asked.)
--| -id_reservation_requester (the requester's open bill at the time of the request)
--| -id_reservation_receiver  (the receiver's open bill at the time of the request)
--|   -- Why the bills: they show which table each person sat at. The chat is deleted when
--|   -- either person's join ends (CUSTOMER CHAT RULE step 6, LEAVING RULE), not only when a
--|   -- bill closes.
--| -status                  (ENUM: 'requested', 'accepted', 'declined')
--| -created_at
--| -answered_at             (timestamptz, nullable. When the receiver accepted or declined.)
--|
--| PRIMARY KEY (id_business, id)
--| CHECK (id_customer_requester <> id_customer_receiver)
--| UNIQUE (id_business, LEAST(id_customer_requester, id_customer_receiver),
--|                      GREATEST(id_customer_requester, id_customer_receiver))
--|   -- one chat per pair per restaurant, whoever asked first. A declined row stays until the
--|   -- visit ends, which is what blocks asking the same person again that evening.
--| No foreign keys to Customer (CUSTOMER ID RULE). Hard-deleted by step 6.
--|

CREATE TABLE public.customer_chat (
  id                       bigserial   NOT NULL,
  id_business              bigint      NOT NULL,
  id_customer_requester    uuid        NOT NULL,
  id_customer_receiver     uuid        NOT NULL,
  id_reservation_requester bigint      NOT NULL,
  id_reservation_receiver  bigint      NOT NULL,
  status                   public.chat_status NOT NULL DEFAULT 'requested',
  created_at               timestamptz NOT NULL DEFAULT pg_catalog.now(),
  answered_at              timestamptz NULL,
  CONSTRAINT customer_chat_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT customer_chat_requester_bill_fkey FOREIGN KEY (id_business, id_reservation_requester)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_chat_receiver_bill_fkey FOREIGN KEY (id_business, id_reservation_receiver)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_chat_not_self_check CHECK (id_customer_requester <> id_customer_receiver),
  CONSTRAINT customer_chat_answered_check CHECK ((status = 'requested') = (answered_at IS NULL))
);

CREATE UNIQUE INDEX customer_chat_pair_idx ON public.customer_chat (id_business,
  LEAST(id_customer_requester, id_customer_receiver), GREATEST(id_customer_requester, id_customer_receiver));
CREATE INDEX customer_chat_receiver_idx ON public.customer_chat (id_business, id_customer_receiver);
