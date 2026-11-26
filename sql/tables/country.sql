-- country:
-- -id
-- -code
-- -name_en
-- -name_ar
-- -name_syr
-- -name_ku
--
-- EXISTS ON:     cloud only
-- PURPOSE:       The fixed list of countries a business or a customer address can be in (CITY LIST RULE). Today Iraq,
--                Saudi Arabia and Canada (owner's decision, 2026-11-25). Read only: no login and no function writes it; a
--                new country comes only as a numbered migration with its cities (SQL FIRST RULE).
--                Why a list and not typed text: one country is written many ways ("Iraq", "العراق", "عێراق"), and search
--                compares rows, not spellings.
-- USED BY:       the city list (city.id_country); the customer app's address and search screens and the staff app's
--                business location setting read it to show the country names.
-- RELATIONSHIPS: country.id → city.id_country   (one-to-many)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id        (bigint) the country's GeoNames id (geonames.org), so a later import keeps the same numbers
--   code      (char 2) the ISO 3166 code, e.g. 'IQ'. Unique.
--   name_en   (varchar 200) the English name; the one shown when the user's language has none
--   name_ar, name_syr, name_ku  (varchar 200, may be empty) the name in Arabic, Syriac and Kurdish Sorani (Arabic
--             script). Empty = the app shows name_en.
-- TRIGGERS:      none
-- FUNCTIONS:     none write it. Read by search_businesses, get_business and checkout_order through city.
-- RULES:
--   Seeded by migration 0116 from GeoNames (CC BY 4.0: the customer app and the staff app show "City data: GeoNames"
--     on their About page, CITY LIST RULE).
--   UNIQUE (code), CHECK code is 2 capital letters.
--   CHECK every name that is filled is not blank, so the app never shows an empty name instead of name_en.
--   No id_business: one list for every business and customer (BUSINESS ISOLATION RULE, NO ID_BUSINESS line).
--   Read by every signed-in login (no secret in it); written by nobody but migrations. Never deleted: cities,
--     business locations and customer addresses point to it.

CREATE TABLE public.country (
  id       bigint       NOT NULL,
  code     char(2)      NOT NULL,
  name_en  varchar(200) NOT NULL,
  name_ar  varchar(200) NULL,
  name_syr varchar(200) NULL,
  name_ku  varchar(200) NULL,
  CONSTRAINT country_pkey PRIMARY KEY (id),
  CONSTRAINT country_code_key UNIQUE (code),
  CONSTRAINT country_code_check CHECK (code ~ '^[A-Z]{2}$'),
  CONSTRAINT country_names_check CHECK (pg_catalog.btrim(name_en) <> '' AND pg_catalog.btrim(COALESCE(name_ar, 'x')) <> ''
    AND pg_catalog.btrim(COALESCE(name_syr, 'x')) <> '' AND pg_catalog.btrim(COALESCE(name_ku, 'x')) <> '')
);
ALTER TABLE public.country ENABLE ROW LEVEL SECURITY;
CREATE POLICY country_read ON public.country FOR SELECT TO authenticated USING (true);
GRANT SELECT ON public.country TO authenticated;
