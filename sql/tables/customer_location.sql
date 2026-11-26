-- customer_location:
-- -id
-- -id_customer
-- -id_city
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
--                city(id) → customer_location(id_city)   (many-to-one; the city gives the country)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id           (bigint) row number
--   -id_customer (uuid. Customer.id = the customer's login id.)
--   id_city      (bigint) the address's city, picked from the city list, which gives its province and country
--                (CITY LIST RULE, 0118). Required on every address saved from 0118 on.
--   province, city  (varchar(200)) the typed province and city of an address saved before 0118 only; empty on every
--                newer address (the city list holds them). Kept, never removed (additive only), so an old address still
--                shows and is still copied onto an order as it was typed.
--   street, unit_number  (varchar(200)) the street and the building or unit
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/add_location.sql, rpc/remove_location.sql, rpc/checkout_order.sql (copies it, with the city's names),
--                rpc/delete_customer_account.sql
-- RULES:
--   May be hard-deleted: the customer removes it, or deletes the account.
--   FOREIGN KEY id_city → city, and CHECK id_city IS NOT NULL, both NOT VALID (0118, SAFE CONSTRAINT RULE): every address
--     saved from 0118 on has a city from the list; an older address keeps its typed city, since no list row can be
--     matched to typed text safely.
--   PRIMARY KEY (id)
--
--   RLS: see policies in RLS section. Customer sees own rows only. Staff never see these rows (no staff policy): a delivery's phone and address reach staff only as the text copied onto the order (CHECKOUT RULE, customer_order_tracking).

CREATE TABLE public.customer_location (
  id          bigserial    NOT NULL,
  id_customer uuid         NOT NULL,
  id_city     bigint       NULL,
  province    varchar(200) NULL,
  city        varchar(200) NULL,
  street      varchar(200) NOT NULL,
  unit_number varchar(200) NULL,
  CONSTRAINT customer_location_pkey PRIMARY KEY (id),
  CONSTRAINT customer_location_customer_fkey FOREIGN KEY (id_customer)
    REFERENCES public.customer (id) ON DELETE RESTRICT,
  CONSTRAINT customer_location_city_fkey FOREIGN KEY (id_city) REFERENCES public.city (id) ON DELETE RESTRICT,
  CONSTRAINT customer_location_city_check CHECK (id_city IS NOT NULL)   -- NOT VALID: older addresses keep their typed city
);

CREATE INDEX customer_location_customer_idx ON public.customer_location (id_customer);
