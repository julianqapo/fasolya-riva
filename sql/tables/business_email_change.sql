-- business_email_change:
-- -id
-- -id_business
-- -id_staff
-- -new_email
-- -status
-- -expires_at
-- -verified_at
-- -created_at
-- -updated_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       The owner's requests to change the business's login email (OWNER EMAIL CHANGE RULE). One row
--                per request: the new email, until when it can be confirmed, and whether it was confirmed. The
--                verification code itself is sent and checked by Supabase (its email-code login, used only to prove
--                the person can read the new inbox); it is never in this table and never reaches the owner's screen.
--                Why: business.email is how the owner is recognised (custom_access_token_hook). When the owner's
--                email changes it must change in business.email too, and only after the new inbox is proven.
--                Example: Riva moves from riva@rivacafe.com to riva@gmail.com; without this nothing changed
--                business.email, she was locked out, and whoever later got the old address became the owner.
-- USED BY:       request_email_change, confirm_email_change, run_cloud_hourly_jobs (expires old requests); the
--                owner's settings screen (through the functions' results).
-- RELATIONSHIPS: business.id → business_email_change.id_business   (one-to-many)
--                staff(id_business, id) → business_email_change(id_business, id_staff)   (one-to-many: the owner who asked)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id           (bigint) the request; the owner's screen keeps it and sends it back with the confirmation
--   id_business  (bigint) the business whose email changes (from the owner's login, never an input)
--   id_staff     (bigint) the owner's staff row, who asked (from the login)
--   new_email    (varchar 320) the new email, trimmed and lowercased; becomes business.email when confirmed
--   status       (email_change_status) 'pending' until confirmed ('verified'), or 'expired': after expires_at, or
--                when a newer request replaces it
--   expires_at   (timestamptz) created_at + 1 hour; a confirmation after it is refused
--   verified_at  (timestamptz) when it was confirmed; set exactly when status = 'verified'
--   created_at, updated_at (timestamptz)
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/request_email_change.sql, rpc/confirm_email_change.sql, rpc/run_cloud_hourly_jobs.sql
-- RULES:
--   PRIMARY KEY (id_business, id); FOREIGN KEY (id_business, id_staff) REFERENCES staff (BUSINESS ISOLATION RULE).
--   UNIQUE (id_business) WHERE status = 'pending': one open request per business; a new request expires the old one.
--     Why: two open requests could each be confirmed, and the email would end on the older one.
--   CHECK verified_at set exactly when 'verified'; CHECK new_email lowercased, trimmed, with an @, at most 320.
--   Never deleted: the rows are the record of who changed the email and when (also for a hybrid business, whose
--     Log on the cloud is read-only). Logins cannot read or write it (RLS on, no policy; RPC ONLY RULE).

CREATE TABLE public.business_email_change (
  id          bigserial    NOT NULL,
  id_business bigint       NOT NULL,
  id_staff    bigint       NOT NULL,
  new_email   varchar(320) NOT NULL,
  status      public.email_change_status NOT NULL DEFAULT 'pending',
  expires_at  timestamptz  NOT NULL,
  verified_at timestamptz  NULL,
  created_at  timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  updated_at  timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_email_change_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT business_email_change_id_key UNIQUE (id),
  CONSTRAINT business_email_change_business_fkey FOREIGN KEY (id_business)
    REFERENCES public.business (id) ON DELETE RESTRICT,
  CONSTRAINT business_email_change_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT business_email_change_verified_check CHECK ((status = 'verified') = (verified_at IS NOT NULL)),
  CONSTRAINT business_email_change_email_check
    CHECK (new_email = pg_catalog.lower(pg_catalog.btrim(new_email)) AND new_email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$')
);
CREATE UNIQUE INDEX business_email_change_one_pending ON public.business_email_change (id_business) WHERE status = 'pending';
ALTER TABLE public.business_email_change ENABLE ROW LEVEL SECURITY;
