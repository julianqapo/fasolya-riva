-- customer_contact:
-- -id
-- -id_customer
-- -phone_number
--
-- EXISTS ON:     cloud only
-- PURPOSE:       Phone numbers a customer saved for delivery orders. Staff never read them: an
--                order carries its own text copy (CHECKOUT RULE).
-- USED BY:       the customer app (add_contact, remove_contact, checkout_order).
-- RELATIONSHIPS: customer(id) → customer_contact(id_customer)   (one-to-many)
-- FIELDS:
--   id            (bigint) row number
--   id_customer   (uuid) the customer
--   phone_number  (varchar(30))
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/add_contact.sql, rpc/remove_contact.sql, rpc/checkout_order.sql (copies it),
--                rpc/delete_customer_account.sql
-- RULES:
--   FK to customer ON DELETE RESTRICT: a customer row is never deleted (its contacts are removed first).
--   May be hard-deleted: the customer removes it, or deletes the account (SOFT-DELETE RULE).
--   RLS: only the customer reads their own rows.

CREATE TABLE public.customer_contact (
  id           bigserial   NOT NULL,
  id_customer  uuid        NOT NULL,
  phone_number varchar(30) NOT NULL,
  CONSTRAINT customer_contact_pkey PRIMARY KEY (id),
  CONSTRAINT customer_contact_customer_fkey FOREIGN KEY (id_customer)
    REFERENCES public.customer (id) ON DELETE RESTRICT
);

CREATE INDEX customer_contact_customer_idx ON public.customer_contact (id_customer);
