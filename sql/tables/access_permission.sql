-- access_permission:
-- -id
-- -id_business
-- -id_staff
-- -id_access_list
-- -is_active
-- -created_at
-- -updated_at
--
-- EXISTS ON:     both, synced
-- PURPOSE:       Which permissions each staff member holds. One row per staff member and
--                permission, switched on or off, so the history of who had what stays. The owner
--                needs no rows: the owner holds every permission.
-- USED BY:       permissions page (set_staff_permission); fn_staff_login on every staff action.
-- RELATIONSHIPS:
--   staff(id_business, id) → access_permission(id_business, id_staff)   (one-to-many)
--   access_list(id) → access_permission(id_access_list)   (one-to-many)
-- FIELDS:
--   id              (bigint) row number
--   id_business     (bigint) the business
--   id_staff        (bigint) the staff member
--   id_access_list  (bigint) the permission (access_list has fixed ids on every server)
--   is_active       (boolean) true = held; false = taken away (row kept for history)
--   created_at      (timestamptz) when first given
--   updated_at      (timestamptz) when last switched on or off
-- TRIGGERS:
--   a_sync_enqueue              AFTER INSERT/UPDATE/DELETE, local server only → triggers/fn_sync_enqueue.sql
--   trg_access_permission_mirror_guard  BEFORE INSERT/UPDATE/DELETE → triggers/fn_mirror_guard.sql (the cloud
--                               copy of a hybrid business is read-only, SYNC LOCK GUARD)
--   trg_access_permission_block_on_lockdown  BEFORE INSERT/UPDATE/DELETE → triggers/fn_block_on_lockdown.sql
-- FUNCTIONS:     rpc/set_staff_permission.sql (writes, GRANT LIMIT RULE), rpc/fn_staff_login.sql and rpc/fn_has_permission.sql (read)
-- RULES:
--   UNIQUE (id_business, id_staff, id_access_list): one row per staff member per permission. Why:
--     with two rows, taking one away leaves the other still granting it.
--   GRANT LIMIT RULE: only someone holding 'grant_permissions' changes it, and only for
--     permissions they hold themselves; never on the owner's row.
--   Never hard-deleted: switched off instead (SOFT-DELETE RULE).

-- DESIGN NOTES: moved word for word from the design notes on 2026-11-22. This is now the
-- only place they are written; the header above is the short summary of the same table.
-- Each line below starts with '--|'.
--| access_permission:   (DEFINED IN sql/tables/access_permission.sql)
--| -id
--| -id_business
--| -id_staff
--| -id_access_list
--| -is_active (boolean, default true. set false to revoke without losing audit history. Takes effect on the next action, STAFF STILL ACTIVE RULE)
--| -created_at
--| -updated_at (timestamp, nullable)
--|
--| PRIMARY KEY (id_business, id)
--| UNIQUE (id_business, id_staff, id_access_list)
--|   -- One row per staff member per permission. Giving a permission the staff member already
--|   -- has switches that row back on (is_active = true) instead of adding a second one;
--|   -- revoking switches off that one row (is_active = false), so the history stays.
--|   -- Why: with two rows for the same permission, revoking switches off one and the other
--|   -- still grants it. Example: two staff members both give Karim "refund"; the owner revokes it
--|   -- on Friday, the screen shows it off, and Karim keeps refunding because the permission
--|   -- check finds the second row. (Replaced: nothing stopped a second row.)

CREATE TABLE public.access_permission (
  id             bigserial   NOT NULL,
  id_business    bigint      NOT NULL,
  id_staff       bigint      NOT NULL,
  id_access_list bigint      NOT NULL,
  is_active      boolean     NOT NULL DEFAULT true,
  created_at     timestamptz NOT NULL DEFAULT pg_catalog.now(),
  updated_at     timestamptz NULL,
  CONSTRAINT access_permission_pkey PRIMARY KEY (id_business, id),
  CONSTRAINT access_permission_staff_list_key UNIQUE (id_business, id_staff, id_access_list),
  CONSTRAINT access_permission_staff_fkey FOREIGN KEY (id_business, id_staff)
    REFERENCES public.staff (id_business, id) ON DELETE RESTRICT,
  CONSTRAINT access_permission_list_fkey FOREIGN KEY (id_access_list)
    REFERENCES public.access_list (id) ON DELETE RESTRICT
);
