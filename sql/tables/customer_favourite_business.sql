-- customer_favourite_business:
-- -id_customer
-- -id_business
-- -created_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       The businesses a customer pinned as favourites (BUSINESS DIRECTORY RULE). Pinned businesses come first in
--                the customer app's home list and in every search, so a customer finds the places they go back to at once.
-- USED BY:       add_favourite_business, remove_favourite_business (write), search_businesses (reads the caller's own
--                rows), delete_customer_account (deletes them).
-- RELATIONSHIPS: customer.id → customer_favourite_business.id_customer   (one-to-many)
--                business.id → customer_favourite_business.id_business   (one-to-many)
--                Together: customers ↔ businesses, many-to-many.
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id_customer  (uuid) the customer (Customer.id = their login id)
--   id_business  (bigint) the business they pinned
--   created_at   (timestamptz) when they pinned it
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/add_favourite_business.sql, rpc/remove_favourite_business.sql, rpc/search_businesses.sql,
--                rpc/delete_customer_account.sql
-- RULES:
--   PRIMARY KEY (id_customer, id_business): a business is pinned at most once per customer, so a double tap or a
--     "Try again" never pins it twice.
--   FOREIGN KEYS to customer and business: a pin always points to a real account and a real business.
--   May be hard-deleted (SOFT-DELETE RULE list): when the customer unpins it, or deletes their account. Why safe: it is
--     the customer's own setting; nothing points to it.
--   A closed business stays pinned (the app shows it as closed); search shows only open ones.
--   Nobody reads the table directly: no business sees who pinned it (the customer's own choice), and the customer reads
--     their pins only through search_businesses. Logins have no right on it at all (RPC ONLY RULE).

CREATE TABLE public.customer_favourite_business (
  id_customer uuid        NOT NULL,
  id_business bigint      NOT NULL,
  created_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT customer_favourite_business_pkey PRIMARY KEY (id_customer, id_business),
  CONSTRAINT customer_favourite_business_customer_fkey FOREIGN KEY (id_customer) REFERENCES public.customer (id) ON DELETE RESTRICT,
  CONSTRAINT customer_favourite_business_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT
);
ALTER TABLE public.customer_favourite_business ENABLE ROW LEVEL SECURITY;
GRANT DELETE ON public.customer_favourite_business TO fasolya_api;
