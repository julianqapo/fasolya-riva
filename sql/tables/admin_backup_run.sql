-- admin_backup_run:
-- -id
-- -name
-- -file_name
-- -size_bytes
-- -finished_at
--
-- EXISTS ON:     cloud only
-- PURPOSE:       One row per night's backup copy that reached Cloudflare R2 (.github/workflows/backup.yml). The admin app
--                shows the newest, and an alert is raised when it is more than 26 hours old.
--                Why only the copies that worked: a run that fails in its first seconds cannot report anything, so the
--                missing row is the alarm. Example: from 16 to 19 December 2026 every run failed in 4 seconds and nobody
--                saw it; with this table the admin app would have said "no backup since 15 December" on the 17th.
-- USED BY:       the backup workflow, at the end of a copy that worked (admin_record_backup, 0383); the admin app's backup
--                card (admin_list_backups); the alert job (backup_missing, 0385).
-- RELATIONSHIPS: none
-- FIELDS:
--   id           (bigint) row number
--   name         (varchar(40)) the folder in the bucket: production; dev until 2026-12-22 (BACKUP_NAME)
--   file_name    (text) the copy's file name in that folder, e.g. fasolya-dev-2026-12-20T0459Z.dump.gpg
--   size_bytes   (bigint) its size
--   finished_at  (timestamptz) when it was sent
-- TRIGGERS:      none
-- FUNCTIONS:     rpc/admin_record_backup.sql (insert), rpc/admin_list_backups.sql (read), rpc/fn_admin_find_alerts.sql
--                (read: backup_missing, 0385)
-- RULES:
--   ADMIN TABLE RULE (sql/RULES.md): cloud only, no login has any right on it.
--   No id_business: a copy holds the whole database (NO ID_BUSINESS list).
--   CHECK name lower-case letters, digits and hyphens, 1 to 40; file_name 1 to 200 characters, no control characters.
--   CHECK size_bytes > 1024. Why: the workflow refuses a smaller copy as broken; a row saying it worked must agree.
--   UNIQUE (name, file_name): the same copy is reported once.
--   Never deleted: a year of rows is a few hundred lines.

CREATE TABLE public.admin_backup_run (
  id           bigserial   NOT NULL,
  name         varchar(40) NOT NULL,
  file_name    text        NOT NULL,
  size_bytes   bigint      NOT NULL,
  finished_at  timestamptz NOT NULL DEFAULT pg_catalog.now(),
  CONSTRAINT admin_backup_run_pkey PRIMARY KEY (id),
  CONSTRAINT admin_backup_run_file_key UNIQUE (name, file_name),
  CONSTRAINT admin_backup_run_name_check CHECK (name ~ '^[a-z0-9-]{1,40}$'),
  CONSTRAINT admin_backup_run_file_check CHECK (pg_catalog.char_length(file_name) BETWEEN 1 AND 200 AND file_name !~ '[[:cntrl:]]'),
  CONSTRAINT admin_backup_run_size_check CHECK (size_bytes > 1024)
);
ALTER TABLE public.admin_backup_run ENABLE ROW LEVEL SECURITY;   -- no policy, no grant: only admin functions (ADMIN TABLE RULE)
