-- business:
-- -id
-- -organization_slug
-- -email
-- -name
-- -id_business_type
-- -sync_type
-- -timezone
-- -closed_at
-- -subscribed_until
-- -created_at
--
-- EXISTS ON:     both, not synced
-- PURPOSE:       One row per business (a restaurant, hotel, shop or clinic). It is the tenant:
--                every other business table points to it with id_business, and nothing done for
--                one business ever touches another (BUSINESS ISOLATION RULE). A business is never
--                deleted, only closed (CLOSED BUSINESS RULE).
-- USED BY:       sign-up (register_business, cloud); staff login (slug); the customer link
--                go.fasolya.com/<slug> (get_business); the local server address
--                <slug>.local.fasolya.com; every function (fn_block_on_lockdown reads closed_at;
--                fn_business_today reads timezone);
--                the shop PC's tickets (timezone, shop-pc/server/src/printing/zone.ts); the SYNC BARRIER and SWITCH FROM CLOUD TO
--                HYBRID (sync_type).
-- RELATIONSHIPS:
--   business_type.id → business.id_business_type   (many-to-one)
--   business.id → <every business table>.id_business   (one-to-many)
--   business.id → business_sync.id_business, daily_job_run.id_business   (one-to-one)
-- FIELDS:        the exact SQL type of each field is in CREATE TABLE below.
--   id                 (bigint) the business number, given by the cloud at sign-up. A new local
--                      server copies it from the cloud (LOCAL START RULE), so it is the same on
--                      both. Must stay below 2,147,483,647 (LOCK NAMES).
--   -organization_slug (varchar(40), NOT NULL. The business's link name, e.g. 'riva'. Staff log in
--                      with it (no email, like AWS), and it is in the customer link
--                      go.fasolya.com/<organization_slug> and the local server address
--                      <organization_slug>.local.fasolya.com. See SLUG RULE below.)
--   email              (varchar(320)) the owner's login email, taken from the confirmed login at
--                      sign-up, never typed (BUSINESS REGISTRATION RULE step 0); changed only by
--                      confirm_email_change, after the new inbox is proven (OWNER EMAIL CHANGE RULE)
--   name               (varchar(200)) the business's own name, in any language
--   -id_business_type (FOREIGN KEY, NOT NULL. references business_type(id).
--                      Required at insert. Set at sign-up from the address the
--                      owner signed up on (restaurant.fasolya.com → 'restaurant',
--                      hotel.fasolya.com → 'hotel', ...); the owner never picks it
--                      from a list. Immutable after creation — a business cannot
--                      change its type; see trg_business_lock_type below.)
--     Type: bigint.
--   -sync_type (ENUM: 'cloud', 'hybrid', NOT NULL, default 'cloud'.
--               Always 'cloud' at registration (CLOUD FIRST RULE, below); sign-up never
--               asks for it. (Replaced: set from a mode selector on the sign-up form, default
--               'hybrid'.)
--               'hybrid'  → Mode A. Local server is the source of truth.
--               'cloud'   → Mode B. Cloud Postgres is the source of truth.
--               CAN be changed later, but only by the two switch procedures:
--               hybrid → cloud by the SYNC BARRIER, cloud → hybrid by SWITCH
--               FROM CLOUD TO HYBRID. Each writes it on the cloud and on the
--               local server itself. Business is not synced, so each server has
--               its own copy. Apps read it to know which server to connect to.
--               On the local server, sync_type = 'cloud' means the switch is
--               finished and the local server rejects every write for good.)
--   -timezone  (varchar, NOT NULL. IANA time zone name, e.g. 'Asia/Baghdad'. Set at
--               signup from the owner's location.)
--     "Today" for this business is always fn_business_today, never CURRENT_DATE (TIME RULE).
--   -closed_at (timestamptz, nullable. NULL = open. Set once, when the owner closes the business
--               (CLOSED BUSINESS RULE below); never set back to NULL by the app.)
--   -subscribed_until (timestamptz, nullable. Cloud: the end of the business's latest month in business_subscription
--               (the free month, then each payment), a cache written only by trg_business_subscription_apply and held
--               by trg_business_subscribed_until_guard (SUBSCRIPTION RULE, 0113/0114). Later than now = the business
--               may use the cloud; NULL or past = unpaid: no new bills, bookings, suppliers, invoices or products on
--               the cloud, no online orders or customer requests, no sync (fn_require_subscription, apply_sync_batch).
--               Local server: always NULL and never read; the local version is free.
--               Why here and not only in business_subscription: the write gate is one function on both servers, and a
--               function on both never reads a cloud-only table.)
--   -created_at (timestamptz, NOT NULL, default now(). When the business signed up.)
--     Why: "today" must be the business's own day. CURRENT_DATE is the date where
--     the SERVER is: the local PC in Baghdad is UTC+3 but Supabase runs on UTC.
--     At 01:00 on the 17th in Baghdad the cloud still thinks it is the 16th, so a
--     batch that expired on the 16th would not show as expired for 3 hours, and sales
--     just after midnight on the 1st would land in the previous month's report.
-- TRIGGERS:
--   trg_business_create_owner_staff      AFTER INSERT → triggers/fn_business_create_owner_staff.sql
--   trg_business_create_invoice_counter  AFTER INSERT → triggers/fn_business_create_invoice_counter.sql
--   trg_business_create_sync_state       AFTER INSERT → triggers/fn_business_create_sync_state.sql
--   trg_business_lock_type               BEFORE UPDATE (type changes) → triggers/fn_business_lock_type.sql
--   trg_business_subscribed_until_guard  BEFORE UPDATE (subscribed_until changes), cloud only
--                                        → triggers/fn_business_subscribed_until_guard.sql
--   trg_business_subscribed_until_insert BEFORE INSERT (subscribed_until set), cloud only → same function
-- FUNCTIONS:
--   rpc/register_business.sql (inserts it), rpc/close_business.sql (sets closed_at),
--   rpc/confirm_email_change.sql (email), rpc/request_email_change.sql (reads email),
--   rpc/get_business.sql (customers read name, type, closed, takes orders), fn_require_subscription and
--   apply_sync_batch (read subscribed_until), fn_queue_paid_time_reminders (reads subscribed_until: the owner's reminders,
--   PUSH RULE), push_batch (reads the name for the notification), fn_block_on_lockdown and every
--   staff function (read it), the SYNC BARRIER / switch functions (sync_type).
-- RULES:
--   UNIQUE (organization_slug), globally. Why: staff log in with it and it is a web address; two
--     businesses with one slug would share a login page and a customer link.
--   UNIQUE (email). Why: the owner logs in with it; one email owns at most one business. It stays
--     taken after the business closes (owner's decision 2026-11-22).
--   CHECK the email is never the stand-in of a Face ID account (@passkey.fasolya.com, 0392, PASSKEY SIGN-UP RULE): no inbox
--     receives it. Why: the owner is reached and recognised by this email. Example: a script signs up with Face ID, takes the
--     link name "riva" for a business whose owner can never be written to, and Riva cannot have her own name.
--   Never hard-deleted (SOFT-DELETE RULE, CLOSED BUSINESS RULE): the function owner has no DELETE
--     on it.
--   RLS: staff and owner read their own business; the local server's logins read their own;
--     customers read only through get_business (it hides the owner's email).
--   CHECK slug format and CHECK slug not reserved: SLUG RULE (sql/RULES.md).
--   (is_lockdown_mode lives on `business_sync`, not here. The barrier
--    is local-enforced; only the local copy of business_sync is read
--    or written. See the business_sync section below.)
--
--   UNIQUE (organization_slug)   -- globally unique, login depends on it
--
--   Trigger:
--
--     trg_business_lock_type (BEFORE UPDATE ON Business)
--       Fires: WHEN (OLD.id_business_type IS DISTINCT FROM NEW.id_business_type)
--       RAISE EXCEPTION 'business %: its business type cannot change', NEW.id
--         USING ERRCODE = 'check_violation',
--               DETAIL  = json_build_object('code','BUSINESS_TYPE_LOCKED','table','business','id',NEW.id)::text;
--       Why: the type picks the screens, words, address and app icon (CLAUDE.md, Business types),
--       and its records were made for that type. Example: a restaurant switched to "hotel" would
--       have its tables shown as rooms and its kitchen orders on a check-in screen, and its staff
--       would be sent to hotel.fasolya.com. A business of another type signs up again on that
--       type's address. (Added 2026-11-22: the field said "see trigger below", but no trigger
--       was written.)
--       Sync pushes do not reach it (Business is not synced), and the LOCAL START download runs
--       with triggers off.
--
--   UNIQUE (email)

CREATE TABLE public.business (
  id                bigserial    NOT NULL,
  organization_slug varchar(40)  NOT NULL,
  email             varchar(320) NOT NULL,
  name              varchar(200) NOT NULL,
  id_business_type  bigint       NOT NULL,
  sync_type         public.sync_type NOT NULL DEFAULT 'cloud',
  timezone          varchar(64)  NOT NULL,
  closed_at         timestamptz  NULL,
  subscribed_until  timestamptz  NULL,   -- added by 0113 (SUBSCRIPTION RULE)
  created_at        timestamptz  NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT business_pkey PRIMARY KEY (id),
  CONSTRAINT business_organization_slug_key UNIQUE (organization_slug),
  CONSTRAINT business_email_key UNIQUE (email),
  -- a fixed list never deleted, and a business is never deleted either
  CONSTRAINT business_id_business_type_fkey FOREIGN KEY (id_business_type)
    REFERENCES public.business_type (id) ON DELETE RESTRICT,
  CONSTRAINT business_slug_format_check
    CHECK (organization_slug ~ '^[a-z][a-z0-9-]{1,38}[a-z0-9]$'),
  CONSTRAINT business_slug_reserved_check
    CHECK (organization_slug NOT IN ('login', 'logout', 'signup', 'account', 'orders',
                                     'settings', 'help', 'offline')),
  CONSTRAINT business_id_lock_range_check CHECK (id < 2147483647),
  -- DATABASE IS THE GATE RULE (0068): the owner's login compares emails in lowercase (custom_access_token_hook)
  CONSTRAINT business_email_lower_check CHECK (email = pg_catalog.lower(email)),
  -- a Face ID account's stand-in address receives no mail (0392)
  CONSTRAINT business_email_real_check CHECK (pg_catalog.lower(email) NOT LIKE '%@passkey.fasolya.com')
);
