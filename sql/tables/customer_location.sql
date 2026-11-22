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

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| customer_location:   (DEFINED IN sql/tables/customer_location.sql)
--| -id
--| -id_customer (uuid. Customer.id = the customer's login id.)
--| -province
--| -city
--| -street
--| -unit_number
--|
--| PRIMARY KEY (id)
--|
--| RLS: see policies in RLS section. Customer sees own rows only. Staff never see these rows (no staff policy): a delivery's phone and address reach staff only as the text copied onto the order (CHECKOUT RULE, customer_order_tracking).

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
