-- business:
-- -id
-- -organization_slug
-- -email
-- -name
-- -id_business_type
-- -sync_type
-- -timezone
-- -closed_at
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
--                fn_business_today reads timezone); the SYNC BARRIER and SWITCH FROM CLOUD TO
--                HYBRID (sync_type).
-- RELATIONSHIPS:
--   business_type.id → business.id_business_type   (many-to-one)
--   business.id → <every business table>.id_business   (one-to-many)
--   business.id → business_sync.id_business, daily_job_run.id_business   (one-to-one)
-- FIELDS:
--   id                 (bigint) the business number, given by the cloud at sign-up. A new local
--                      server copies it from the cloud (LOCAL START RULE), so it is the same on
--                      both. Must stay below 2,147,483,647 (LOCK NAMES).
--   organization_slug  (varchar(40)) the link name, e.g. 'riva': staff log in with it, and it is
--                      in go.fasolya.com/<slug> and <slug>.local.fasolya.com (SLUG RULE)
--   email              (varchar(320)) the owner's login email, taken from the confirmed login at
--                      sign-up, never typed (BUSINESS REGISTRATION RULE step 0)
--   name               (varchar(200)) the business's own name, in any language
--   id_business_type   (bigint) its type; set from the sign-up address, never changes
--   sync_type          (sync_type: cloud | hybrid) which server is the source of truth; always
--                      'cloud' at sign-up (CLOUD FIRST RULE), changed only by SWITCH FROM CLOUD
--                      TO HYBRID or the SYNC BARRIER
--   timezone           (varchar(64)) IANA name, e.g. 'Asia/Baghdad'; "today" for this business
--                      is always fn_business_today, never CURRENT_DATE (TIME RULE)
--   closed_at          (timestamptz) NULL = open; set once when the owner closes it
--   created_at         (timestamptz) when it signed up
-- TRIGGERS:
--   trg_business_create_owner_staff      AFTER INSERT → triggers/fn_business_create_owner_staff.sql
--   trg_business_create_invoice_counter  AFTER INSERT → triggers/fn_business_create_invoice_counter.sql
--   trg_business_create_sync_state       AFTER INSERT → triggers/fn_business_create_sync_state.sql
--   trg_business_lock_type               BEFORE UPDATE (type changes) → triggers/fn_business_lock_type.sql
-- FUNCTIONS:
--   rpc/register_business.sql (inserts it), rpc/close_business.sql (sets closed_at),
--   rpc/get_business.sql (customers read name, type, closed), fn_block_on_lockdown and every
--   staff function (read it), the SYNC BARRIER / switch functions (sync_type).
-- RULES:
--   UNIQUE (organization_slug), globally. Why: staff log in with it and it is a web address; two
--     businesses with one slug would share a login page and a customer link.
--   CHECK slug format: 3–40 characters, lowercase English letters, digits and hyphens, starts
--     with a letter, does not end with a hyphen (SLUG RULE). Why: the slug is part of a domain
--     name; "riva café" breaks the link and no certificate can be issued for it.
--   CHECK slug not reserved: never a top-level page name of the customer app (the ONE list, SLUG
--     RULE). Why: a business called "orders" would get go.fasolya.com/orders, the customer app's
--     own orders page, and its customers could never reach its menu.
--   UNIQUE (email). Why: the owner logs in with it; one email owns at most one business. It stays
--     taken after the business closes (owner's decision 2026-11-22).
--   id_business_type never changes (trg_business_lock_type). Why: the type picks the screens and
--     the address; a restaurant turned "hotel" would show its tables as rooms.
--   Never hard-deleted (SOFT-DELETE RULE, CLOSED BUSINESS RULE): the function owner has no DELETE
--     on it.
--   Not synced: each server has its own copy; the switch steps write sync_type on both.
--   RLS: staff and owner read their own business; the local server's logins read their own;
--     customers read only through get_business (it hides the owner's email).

CREATE TABLE public.business (
  id                bigserial    NOT NULL,
  organization_slug varchar(40)  NOT NULL,
  email             varchar(320) NOT NULL,
  name              varchar(200) NOT NULL,
  id_business_type  bigint       NOT NULL,
  sync_type         public.sync_type NOT NULL DEFAULT 'cloud',
  timezone          varchar(64)  NOT NULL,
  closed_at         timestamptz  NULL,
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
  CONSTRAINT business_id_lock_range_check CHECK (id < 2147483647)
);
