-- city:
-- -id
-- -id_country
-- -name_en
-- -name_ar
-- -name_syr
-- -name_ku
-- -province_en
-- -province_ar
-- -province_syr
-- -province_ku
-- -latitude
-- -longitude
-- -population
--
-- EXISTS ON:     cloud only
-- PURPOSE:       The fixed list of cities and towns a business or a customer address can be in (CITY LIST RULE): every
--                town of at least 1,000 people, and every province or district seat, in the countries of the country
--                list (1,996 towns, migration 0116). Read only: a missing town or a Syriac name comes only as a numbered
--                migration (SQL FIRST RULE).
--                Why a list: one city is written many ways ("Erbil", "Hawler", "أربيل", "ھەولێر"); with typed text a
--                customer searching "Erbil" would never find a shop whose owner typed "أربيل".
-- USED BY:       business_location.id_city (where a business is), customer_location.id_city (a delivery address),
--                search_businesses (search by city), get_business and checkout_order (the names shown and copied).
-- RELATIONSHIPS: country.id → city.id_country   (many-to-one)
--                city.id → business_location.id_city   (one-to-many)
--                city.id → customer_location.id_city   (one-to-many)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id           (bigint) the town's GeoNames id (geonames.org), so a later import keeps the same numbers
--   id_country   (bigint) the country it is in
--   name_en      (varchar 200) the English name; the one shown when the user's language has none
--   name_ar, name_syr, name_ku  (varchar 200, may be empty) the name in Arabic, Syriac and Kurdish Sorani. Empty = the
--                app shows name_en. GeoNames has almost no Syriac names: they are added by migration, checked by a
--                Syriac speaker (pending-issues.md: Syriac city names).
--   province_en, province_ar, province_syr, province_ku  (varchar 200, may be empty) the province or region it is in,
--                shown next to the name so two towns with one name can be told apart (e.g. two "Springfield" in Canada).
--   latitude     (numeric 8,6) and longitude (numeric 9,6): the town's centre on the map, in degrees
--   population   (integer) people living there (0 = unknown); the city picker lists bigger towns first
-- TRIGGERS:      none
-- FUNCTIONS:     none write it. Read by search_businesses, set_business_location, add_location, get_business,
--                checkout_order.
-- RULES:
--   Seeded by migration 0116 from GeoNames (CC BY 4.0: the apps show "City data: GeoNames" on their About page).
--   FOREIGN KEY id_country → country: a town always belongs to a country of the list.
--   CHECK latitude is -90 to 90 and longitude -180 to 180: a wrong point would put a shop on the other side of the world
--     in "near me".
--   CHECK population >= 0; CHECK every name that is filled is not blank.
--   No id_business: one list for every business and customer (BUSINESS ISOLATION RULE, NO ID_BUSINESS line).
--   Read by every signed-in login (no secret in it); written by nobody but migrations. Never deleted: business
--     locations and customer addresses point to it.

CREATE TABLE public.city (
  id           bigint       NOT NULL,
  id_country   bigint       NOT NULL,
  name_en      varchar(200) NOT NULL,
  name_ar      varchar(200) NULL,
  name_syr     varchar(200) NULL,
  name_ku      varchar(200) NULL,
  province_en  varchar(200) NULL,
  province_ar  varchar(200) NULL,
  province_syr varchar(200) NULL,
  province_ku  varchar(200) NULL,
  latitude     numeric(8,6) NOT NULL,
  longitude    numeric(9,6) NOT NULL,
  population   integer      NOT NULL DEFAULT 0,
  CONSTRAINT city_pkey PRIMARY KEY (id),
  CONSTRAINT city_country_fkey FOREIGN KEY (id_country) REFERENCES public.country (id) ON DELETE RESTRICT,
  CONSTRAINT city_point_check CHECK (latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180),
  CONSTRAINT city_population_check CHECK (population >= 0),
  CONSTRAINT city_names_check CHECK (pg_catalog.btrim(name_en) <> ''
    AND pg_catalog.btrim(COALESCE(name_ar, 'x')) <> '' AND pg_catalog.btrim(COALESCE(name_syr, 'x')) <> ''
    AND pg_catalog.btrim(COALESCE(name_ku, 'x')) <> '' AND pg_catalog.btrim(COALESCE(province_en, 'x')) <> ''
    AND pg_catalog.btrim(COALESCE(province_ar, 'x')) <> '' AND pg_catalog.btrim(COALESCE(province_syr, 'x')) <> ''
    AND pg_catalog.btrim(COALESCE(province_ku, 'x')) <> '')
);
CREATE INDEX city_country_idx ON public.city (id_country);
ALTER TABLE public.city ENABLE ROW LEVEL SECURITY;
CREATE POLICY city_read ON public.city FOR SELECT TO authenticated USING (true);
GRANT SELECT ON public.city TO authenticated;
