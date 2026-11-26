-- business_location:
-- -id_business
-- -id_city
-- -street
-- -unit_number
-- -directions
-- -latitude
-- -longitude
-- -id_staff
-- -updated_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       Where a business is: its city (from the city list, which gives the country), street, building or unit
--                number, a directions note, and its exact map point (BUSINESS DIRECTORY RULE). One row per business,
--                set by the owner. Customers see it on the business's page; search uses the city and the map point.
--                Why cloud only: search and the customer app run only on the cloud, so a local copy would never be read.
--                Why its own table and not columns on business: business exists on both servers and is not synced, and
--                in hybrid mode the owner sets the location on the cloud address, so it must live where it is written.
-- USED BY:       set_business_location (writes), get_business (shows it), search_businesses (city and "near me"),
--                the owner's settings page on <type>.fasolya.com.
-- RELATIONSHIPS: business.id → business_location.id_business   (one-to-one)
--                city.id → business_location.id_city   (many-to-one)
--                staff (id_business, id) → business_location (id_business, id_staff)   (many-to-one: who set it last)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id_business  (bigint) the business; also the primary key (one location per business)
--   id_city      (bigint) its city, from the city list
--   street       (varchar 200) the street, as the owner writes it
--   unit_number  (varchar 200, may be empty) the building, floor or unit
--   directions   (varchar 500, may be empty) a note for finding it, e.g. "next to the big mosque"
--   latitude, longitude  (numeric 8,6 and 9,6, may be empty, always together) the exact point, from the owner's device
--                ("Use my current location" while at the business). Empty = the business is found by name and city,
--                but not by "near me".
--   id_staff     (bigint) who set it last: the owner
--   updated_at   (timestamptz) when it was set last
-- TRIGGERS:      trg_business_location_near_city (fn_business_location_near_city) BEFORE INSERT OR UPDATE: the map point
--                is at most 50 km from the chosen city's centre (LOCATION_TOO_FAR, 0120)
-- FUNCTIONS:     rpc/set_business_location.sql (insert or update), rpc/get_business.sql, rpc/search_businesses.sql (read)
-- RULES:
--   PRIMARY KEY (id_business): one location per business; set_business_location replaces it.
--   FOREIGN KEY id_city → city: the city is always one of the list (CITY LIST RULE).
--   FOREIGN KEY (id_business, id_staff) → staff: the person who set it is a staff row of the same business
--     (BUSINESS ISOLATION RULE).
--   CHECK street is not blank; unit_number and directions are NULL or not blank.
--   CHECK latitude and longitude are both empty or both set, and on the globe: half a point would put the shop on
--     the equator in "near me".
--   The point is at most 50 km from the chosen city's centre (trg_business_location_near_city, 0120): otherwise city
--     search and "near me" would disagree, e.g. an Erbil restaurant whose point was taken at the owner's home in Duhok.
--   No Log row: in hybrid mode the cloud's Log is read-only (SYNC LOCK GUARD), so id_staff and updated_at are the
--     record of who changed it (P10 list, 04_direct_writes_and_functions.sql).
--   Never deleted: a business keeps its location after it closes; search skips a closed business itself.
--   Read by the business's own staff (RLS); customers and visitors see it only through get_business.

CREATE TABLE public.business_location (
  id_business bigint       NOT NULL,
  id_city     bigint       NOT NULL,
  street      varchar(200) NOT NULL,
  unit_number varchar(200) NULL,
  directions  varchar(500) NULL,
  latitude    numeric(8,6) NULL,
  longitude   numeric(9,6) NULL,
  id_staff    bigint       NOT NULL,
  updated_at  timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_location_pkey PRIMARY KEY (id_business),
  CONSTRAINT business_location_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_location_city_fkey FOREIGN KEY (id_city) REFERENCES public.city (id) ON DELETE RESTRICT,
  CONSTRAINT business_location_staff_fkey FOREIGN KEY (id_business, id_staff) REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT business_location_text_check CHECK (pg_catalog.btrim(street) <> '' AND pg_catalog.btrim(COALESCE(unit_number, 'x')) <> ''
    AND pg_catalog.btrim(COALESCE(directions, 'x')) <> ''),
  CONSTRAINT business_location_point_check CHECK ((latitude IS NULL) = (longitude IS NULL)
    AND COALESCE(latitude BETWEEN -90 AND 90 AND longitude BETWEEN -180 AND 180, true))
);
CREATE INDEX business_location_city_idx ON public.business_location (id_city);
ALTER TABLE public.business_location ENABLE ROW LEVEL SECURITY;
CREATE POLICY business_location_staff_read ON public.business_location FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_staff_business()));
GRANT SELECT ON public.business_location TO authenticated;
