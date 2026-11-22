-- customer_location:
-- -id
-- -id_customer
-- -province
-- -city
-- -street
-- -unit_number
--
-- EXISTS ON:     cloud only
-- PURPOSE:       Addresses a customer saved for delivery orders. Staff never read them: an order
--                carries its own text copy (CHECKOUT RULE).
-- USED BY:       the customer app (add_location, remove_location, checkout_order).
-- RELATIONSHIPS: customer(id) → customer_location(id_customer)   (one-to-many)
-- FIELDS:
--   id           (bigint) row number
--   id_customer  (uuid) the customer
--   province, city, street, unit_number  (varchar(200)) the address parts
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/add_location.sql, rpc/remove_location.sql, rpc/checkout_order.sql (copies it),
--                rpc/delete_customer_account.sql
-- RULES:
--   May be hard-deleted: the customer removes it, or deletes the account.
--   RLS: only the customer reads their own rows.

CREATE TABLE public.customer_location (
  id          bigserial    NOT NULL,
  id_customer uuid         NOT NULL,
  province    varchar(200) NULL,
  city        varchar(200) NOT NULL,
  street      varchar(200) NOT NULL,
  unit_number varchar(200) NULL,
  CONSTRAINT customer_location_pkey PRIMARY KEY (id),
  CONSTRAINT customer_location_customer_fkey FOREIGN KEY (id_customer)
    REFERENCES public.customer (id) ON DELETE RESTRICT
);

CREATE INDEX customer_location_customer_idx ON public.customer_location (id_customer);
