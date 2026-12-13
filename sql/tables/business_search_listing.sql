-- business_search_listing:
-- -id_business
-- -is_listed
-- -id_staff
-- -updated_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       Whether the owner lets search engines show the business (SEARCH LISTING RULE, part 5 of BUSINESS DIRECTORY
--                RULE, owner 2026-12-12): listed (and no row = never chosen = listed, 0294), its page go.fasolya.com/<slug>
--                may be found in Google and is named in the customer app's sitemap; turned off, its page tells search
--                engines to leave it out. One row per business, set by the owner.
--                Why on by default (owner, 2026-12-12, 0294; replaced the same day: off until the owner turned it on): a new
--                restaurant should be found in Google from its first day without finding a setting. Example: Riva signs up
--                and "Riva Erbil" finds go.fasolya.com/riva; a home kitchen for its regulars only turns it off.
--                Why cloud only: the customer app and its sitemap run only on the cloud; in hybrid mode the owner sets it on
--                the cloud address, as the location (business_location).
-- USED BY:       set_search_listing (writes), list_search_listings (the sitemap), get_business (in_search), the owner's
--                Settings → Business page on <type>.fasolya.com.
-- RELATIONSHIPS: business.id → business_search_listing.id_business   (one-to-one)
--                staff (id_business, id) → business_search_listing (id_business, id_staff)   (many-to-one: who set it last)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id_business  (bigint) the business; also the primary key (one choice per business)
--   is_listed    (boolean) true: search engines may show it; false: they are told to leave it out (no row: shown)
--   id_staff     (bigint) who set it last: the owner
--   updated_at   (timestamptz) when it was set last; the sitemap's "last changed" for the page
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/set_search_listing.sql (insert or update), rpc/list_search_listings.sql, rpc/get_business.sql (read)
-- RULES:
--   PRIMARY KEY (id_business): one choice per business; set_search_listing replaces it.
--   FOREIGN KEY (id_business, id_staff) → staff: the person who set it is a staff row of the same business
--     (BUSINESS ISOLATION RULE).
--   No Log row: in hybrid mode the cloud's Log is read-only (SYNC LOCK GUARD), so id_staff and updated_at are the record
--     of who changed it (P10 list, 04_direct_writes_and_functions.sql).
--   Never deleted: turning it off sets is_listed false. A closed business keeps its row; the sitemap and get_business
--     skip a closed business themselves.
--   Read by the business's own staff (RLS); visitors see only the listed businesses' links, through list_search_listings.

CREATE TABLE public.business_search_listing (
  id_business bigint      NOT NULL,
  is_listed   boolean     NOT NULL,
  id_staff    bigint      NOT NULL,
  updated_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_search_listing_pkey PRIMARY KEY (id_business),
  CONSTRAINT business_search_listing_business_fkey FOREIGN KEY (id_business) REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_search_listing_staff_fkey FOREIGN KEY (id_business, id_staff) REFERENCES public.staff (id_business, id) ON DELETE RESTRICT
);
ALTER TABLE public.business_search_listing ENABLE ROW LEVEL SECURITY;
CREATE POLICY business_search_listing_staff_read ON public.business_search_listing FOR SELECT TO authenticated
  USING (id_business = (SELECT public.fn_rls_staff_business()));
GRANT SELECT ON public.business_search_listing TO authenticated;
