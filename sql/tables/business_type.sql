-- business_type:
-- -id
-- -name
--
-- EXISTS ON:     both, not synced
-- PURPOSE:       The fixed list of business types the app supports: restaurant, hotel, retailer,
--                clinic. One row per type, shared by every business. The type decides which
--                screens, words and address a business gets (CLAUDE.md, Business types).
-- USED BY:       register_business (sets business.id_business_type from the address the owner
--                signed up on); the staff and customer apps read business.id_business_type to
--                pick business-types/<type>.ts.
-- RELATIONSHIPS: business_type.id → business.id_business_type (one-to-many)
-- FIELDS:
--   id    (bigint) fixed number per type, the same on every server: 1 restaurant, 2 hotel,
--         3 retailer, 4 clinic
--   name  (varchar(50)) the machine name, exactly the business_type.name values CLAUDE.md uses
--         for route groups and subdomains: 'restaurant', 'hotel', 'retailer', 'clinic'
-- TRIGGERS:      none
-- FUNCTIONS:     register_business (reads it)
-- RULES:
--   Seeded by migration with FIXED ids, never by the app. Why fixed: Business is copied from the
--     cloud to a new local server with its id_business_type number; if the local seed had given
--     'hotel' another number, a hotel would open as a restaurant on its own server.
--   UNIQUE (name): one row per type.
--   A new type is a new row added by a new migration (CLAUDE.md, "Adding a new business type").
--   Logins may read it (no secret in it); nobody writes it at runtime (RPC ONLY RULE).

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| business_type:   (DEFINED IN sql/tables/business_type.sql)
--| -id
--| -name (VARCHAR(50), UNIQUE. Machine-readable string: 'restaurant',
--|        'hotel', 'retailer', 'clinic'. Used in code for branching logic.
--|        If multi-language UI ever needs a translation, add a separate
--|        display_name JSONB column next to this one; `name` stays the code.)
--|
--| PRIMARY KEY (id)
--| UNIQUE (name)
--|
--| Note: business_type is a GLOBAL reference table — one row per type,
--| shared by all tenants. Not per-business. Seeded via migration; the app
--| never inserts into it at runtime.
--|

CREATE TABLE public.business_type (
  id   bigint      NOT NULL,
  name varchar(50) NOT NULL,
  CONSTRAINT business_type_pkey PRIMARY KEY (id),
  CONSTRAINT business_type_name_key UNIQUE (name)
);

INSERT INTO public.business_type (id, name) VALUES
  (1, 'restaurant'), (2, 'hotel'), (3, 'retailer'), (4, 'clinic');
