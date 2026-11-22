-- customer_chat_message:
-- -id
-- -id_business
-- -id_customer_chat
-- -id_customer_sender
-- -body
-- -created_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       The messages of an accepted customer chat. Deleted with the chat.
-- USED BY:       send_chat_message; the customer app reads them live (Realtime, same RLS).
-- RELATIONSHIPS: customer_chat(id_business, id) → customer_chat_message(id_business, id_customer_chat)
-- FIELDS:
--   id                  (bigint) row number
--   id_business         (bigint) the restaurant
--   id_customer_chat    (bigint) the chat
--   id_customer_sender  (uuid) = auth.uid() of the sender, one of the two participants
--   body                (text) 1–1000 characters, never written to system_error_log
--   created_at          (timestamptz)
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/send_chat_message.sql, rpc/fn_discharge_join_row.sql (deletes messages first)
-- RULES:
--   FK to customer_chat ON DELETE CASCADE (design notes): deleting a chat deletes its messages.
--   CHECK body length 1–1000.
--   May be hard-deleted with its chat. RLS: only the two participants read it.

CREATE TABLE public.customer_chat_message (
  id                 bigserial   NOT NULL,
  id_business        bigint      NOT NULL,
  id_customer_chat   bigint      NOT NULL,
  id_customer_sender uuid        NOT NULL,
  body               text        NOT NULL,
  created_at         timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_chat_message_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT customer_chat_message_chat_fkey FOREIGN KEY (id_business, id_customer_chat)
    REFERENCES public.customer_chat (id_business, id) ON DELETE CASCADE,
  CONSTRAINT customer_chat_message_body_check CHECK (pg_catalog.char_length(body) BETWEEN 1 AND 1000)
);

CREATE INDEX customer_chat_message_chat_idx ON public.customer_chat_message (id_business, id_customer_chat, created_at);
