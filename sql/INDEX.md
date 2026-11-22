# SQL index

`sql/` is the source of truth for the database. Rules and change order: see [CLAUDE.md](../CLAUDE.md) section 4.

Start a new file by copying the `_template.sql` in the same folder.

## Tables (`tables/`)

Add one line per table under its group (the groups of the design notes list WHERE EACH TABLE
EXISTS), the same group as its `EXISTS ON` line: `- [table_name](tables/table_name.sql) — what it stores`

Enum types are created in [0002_enum_types](migrations/0002_enum_types.sql); each table file's FIELDS
says which ones it uses.

### Both, synced

_None yet._

### Both, not synced

- [schema_migration](tables/schema_migration.sql) — the migrations this server has run or recorded as not for it
- [business_type](tables/business_type.sql) — the fixed list of business types (restaurant, hotel, retailer, clinic)
- [access_list](tables/access_list.sql) — the fixed list of staff permissions, with their codes
- [business](tables/business.sql) — one row per business: slug, owner email, type, mode, time zone, closed
- [business_sync](tables/business_sync.sql) — a business's sync and mode-switch state on this server
- [system_error_log](tables/system_error_log.sql) — the developer's error log (no login can read it)
- [daily_job_run](tables/daily_job_run.sql) — the last day the nightly check ran for a business on this server
- [request_key](tables/request_key.sql) — the random key of each saved tap, so "Try again" never saves twice

### Cloud only

_None yet._

### Local only

_None yet._

## RPC / stored functions (`rpc/`)

_None yet._ Add one line per function: `- [function_name](rpc/function_name.sql) — what it does`

## Trigger functions (`triggers/`)

_None yet._ Add one line per trigger function: `- [fn_name](triggers/fn_name.sql) — which table, when it fires, what it does`

## Migrations (`migrations/`)

Numbered update steps, run in order, never edited once run. Each starts with a comment: what it
changes, why, which `sql/` files it matches, and where it runs (`RUNS ON: both | cloud | local`).

Add one line per migration: `- [0001_what_changed](migrations/0001_what_changed.sql) — what it changes`

- [0001_roles_privileges_auth](migrations/0001_roles_privileges_auth.sql) — both: roles, no rights for logins by default, pgcrypto, auth.uid()/auth.jwt() on the local server, schema_migration
- [0002_enum_types](migrations/0002_enum_types.sql) — both: every enum type
- [0003_shared_unsynced_tables](migrations/0003_shared_unsynced_tables.sql) — both: business_type and access_list (seeded), business, business_sync, system_error_log, daily_job_run, request_key
