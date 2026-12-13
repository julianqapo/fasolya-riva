-- customer_chat_message:
-- -id
-- -id_business
-- -id_customer_chat
-- -id_customer_sender
-- -body
-- -ciphertext
-- -iv
-- -sender_key
-- -receiver_key
-- -created_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       The messages of an accepted customer chat, locked on the sender's phone (CHAT ENCRYPTION RULE, 0298):
--                the database, the restaurant and Fasolya see only locked text. Deleted with the chat.
-- USED BY:       send_chat_message; the customer app reads them live (Realtime, same RLS).
-- RELATIONSHIPS: customer_chat(id_business, id) → customer_chat_message(id_business, id_customer_chat)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                  (bigint) row number
--   id_business         (bigint) the restaurant
--   id_customer_chat    (bigint) the chat
--   -id_customer_sender  (uuid. = auth.uid() of the caller; must be one of the two participants.)
--   -body                (text, NULL since 0298: plain text is no longer saved; kept, never removed: Database rules 1)
--   -ciphertext          (text: the message locked with AES-GCM, base64, 24–5,600 characters)
--   -iv                  (text: its 12-byte starting value, base64, 16 characters)
--   -sender_key          (text: the sender's phone's public key it was locked with, copied from the chat by send_chat_message)
--   -receiver_key        (text: the other phone's public key; a phone opens a message only if its own key is one of the two)
--     None is ever written to system_error_log.
--   created_at          (timestamptz)
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/send_chat_message.sql (locked messages only, 0298), rpc/fn_discharge_join_row.sql (deletes messages first)
-- RULES:
--   May be hard-deleted with its chat. RLS: only the two participants read it.
--   PRIMARY KEY (id_business, id)
--   FOREIGN KEY (id_business, id_customer_chat) REFERENCES customer_chat(id_business, id) ON DELETE CASCADE
--     deleting a chat deletes its messages.
--   CHECK (char_length(body) BETWEEN 1 AND 1000)
--   CHECK locked only (0298, NOT VALID; the plain messages saved before were deleted by that migration): body empty, the
--     locked text, its iv and both keys there and of their shape. Why: a promise that nobody but the two phones reads the
--     chat must hold even against a function written later.

CREATE TABLE public.customer_chat_message (
  id                 bigserial   NOT NULL,
  id_business        bigint      NOT NULL,
  id_customer_chat   bigint      NOT NULL,
  id_customer_sender uuid        NOT NULL,
  body               text        NULL,
  created_at         timestamptz NOT NULL DEFAULT pg_catalog.now(),
  ciphertext         text        NULL,
  iv                 text        NULL,
  sender_key         text        NULL,
  receiver_key       text        NULL,
  CONSTRAINT customer_chat_message_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT customer_chat_message_chat_fkey FOREIGN KEY (id_business, id_customer_chat)
    REFERENCES public.customer_chat (id_business, id) ON DELETE CASCADE,
  CONSTRAINT customer_chat_message_body_check CHECK (pg_catalog.char_length(body) BETWEEN 1 AND 1000),
  CONSTRAINT customer_chat_message_locked_check CHECK (body IS NULL AND ciphertext ~ '^[A-Za-z0-9+/]+={0,2}$' AND pg_catalog.char_length(ciphertext) BETWEEN 24 AND 5600
    AND pg_catalog.char_length(ciphertext) % 4 = 0 AND iv ~ '^[A-Za-z0-9+/]{16}$' AND sender_key ~ '^B[A-Za-z0-9+/]{86}=$' AND receiver_key ~ '^B[A-Za-z0-9+/]{86}=$') NOT VALID
);

CREATE INDEX customer_chat_message_chat_idx ON public.customer_chat_message (id_business, id_customer_chat, created_at);
