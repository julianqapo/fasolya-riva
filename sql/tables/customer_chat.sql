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
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                        (bigint) row number
--   id_business               (bigint) the restaurant
--   -id_customer_requester   (uuid. Who asked. = auth.uid() of the caller.)
--   -id_customer_receiver    (uuid. Who was asked.)
--   -id_reservation_requester (the requester's open bill at the time of the request)
--     Type: bigint.
--   -id_reservation_receiver  (the receiver's open bill at the time of the request)
--     Why the bills: they show which table each person sat at. The chat is deleted when
--     either person's join ends (CUSTOMER CHAT RULE step 6, LEAVING RULE), not only when a
--     bill closes.
--     Type: bigint.
--   -status                  (ENUM: 'requested', 'accepted', 'declined')
--   created_at                (timestamptz)
--   -answered_at             (timestamptz, nullable. When the receiver accepted or declined.)
--   -requester_key           (text, nullable. The asker's phone's P-256 public key, base64; set by set_chat_key; CHAT ENCRYPTION RULE, 0298.)
--   -receiver_key            (text, nullable. The same for the person asked.)
-- TRIGGERS:      trg_customer_chat_answer_final  BEFORE UPDATE → triggers/fn_answer_final.sql: an answered request keeps
--                its answer (DATABASE IS THE GATE RULE, 0069)
--                trg_customer_chat_subscription  BEFORE INSERT → triggers/fn_require_subscription_row.sql: only for a business with
--                paid time left (SUBSCRIPTION_EXPIRED, SUBSCRIPTION RULE, 0114)
-- FUNCTIONS:     rpc/request_chat.sql, rpc/answer_chat.sql, rpc/send_chat_message.sql, rpc/set_chat_key.sql,
--                rpc/block_customer.sql, rpc/fn_discharge_join_row.sql
-- RULES:
--   CHECK requester <> receiver; answered_at set exactly when answered.
--   UNIQUE pair per restaurant (whoever asked first); a declined row stays until the visit ends,
--     which blocks asking again that evening.
--   FKs to reservation ON DELETE RESTRICT (bills are never deleted).
--   May be hard-deleted when either person leaves or one blocks the other.
--   RLS: only the two participants read it. No staff policy.
--   PRIMARY KEY (id_business, id)
--   CHECK (id_customer_requester <> id_customer_receiver)
--   UNIQUE (id_business, LEAST(id_customer_requester, id_customer_receiver),
--                        GREATEST(id_customer_requester, id_customer_receiver))
--     one chat per pair per restaurant, whoever asked first. A declined row stays until the
--     visit ends, which is what blocks asking the same person again that evening.
--   CHECK the two keys' shape ("B" + 86 base64 characters + "=": an uncompressed P-256 point), NOT VALID (0298).
--   No foreign keys to Customer (CUSTOMER ID RULE). Hard-deleted by step 6.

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
  requester_key            text        NULL,
  receiver_key             text        NULL,
  CONSTRAINT customer_chat_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT customer_chat_requester_bill_fkey FOREIGN KEY (id_business, id_reservation_requester)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_chat_receiver_bill_fkey FOREIGN KEY (id_business, id_reservation_receiver)
    REFERENCES public.reservation (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT customer_chat_not_self_check CHECK (id_customer_requester <> id_customer_receiver),
  CONSTRAINT customer_chat_answered_check CHECK ((status = 'requested') = (answered_at IS NULL)),
  CONSTRAINT customer_chat_keys_check CHECK ((requester_key IS NULL OR requester_key ~ '^B[A-Za-z0-9+/]{86}=$') AND (receiver_key IS NULL OR receiver_key ~ '^B[A-Za-z0-9+/]{86}=$')) NOT VALID
);

CREATE UNIQUE INDEX customer_chat_pair_idx ON public.customer_chat (id_business,
  LEAST(id_customer_requester, id_customer_receiver), GREATEST(id_customer_requester, id_customer_receiver));
CREATE INDEX customer_chat_receiver_idx ON public.customer_chat (id_business, id_customer_receiver);
