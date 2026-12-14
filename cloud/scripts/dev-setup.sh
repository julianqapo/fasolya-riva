#!/usr/bin/env bash
# cloud/scripts/dev-setup.sh — builds a development copy of the CLOUD database on THIS computer (DEVELOPMENT DATABASE RULE,
# CLAUDE.md section 4): "fasolya_dev_cloud", built from every migration meant for the cloud, in number order, the way
# sql_test/run.sh builds its cloud database, with the made-up test businesses of sql_test/01_two_businesses.sql (Riva and
# Adam, the same ids) and a password for each waiter. The service tests of the cloud-only parts (online orders, the
# customer app, push, the shop PC's approval) run on it through shared/services/supabase/dev-cloud.int.ts, which answers
# them the way the Supabase project does (NO DUMMY DATA RULE: real rows, made through the real functions).
# Never real data, never another computer.
#
# Usage: cloud/scripts/dev-setup.sh        (DROPS and rebuilds fasolya_dev_cloud every time)
# Needs: psql, a local PostgreSQL. Connection from the PG* variables; defaults to 127.0.0.1:54329, user postgres.
# Then: export FASOLYA_DEV_CLOUD_URL='postgres://postgres@127.0.0.1:54329/fasolya_dev_cloud'
set -euo pipefail
cd "$(dirname "$0")/../.."
export PGHOST="${PGHOST:-127.0.0.1}" PGPORT="${PGPORT:-54329}" PGUSER="${PGUSER:-postgres}"
case "$PGHOST" in
  127.0.0.1|localhost|::1) ;;
  *) echo "Refusing to run: PGHOST=$PGHOST is not this computer. The dev database is built only here." >&2; exit 1 ;;
esac
DB=fasolya_dev_cloud
PSQL=(psql -X -q -v ON_ERROR_STOP=1)
WAITER_PASSWORD="Waiter#2026"   # made up: this database holds test data only, on this computer only

"${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $DB" -c "CREATE DATABASE $DB"
"${PSQL[@]}" -d "$DB" -c "ALTER DATABASE $DB SET app.origin = 'cloud'" -c "ALTER DATABASE $DB SET timezone = 'UTC'"
for f in sql/migrations/[0-9][0-9][0-9][0-9]_*.sql; do
  base=$(basename "$f" .sql); version=$((10#${base%%_*})); name=${base#*_}
  runs_on=$(grep -m1 -E '^-- RUNS ON:' "$f" | sed -E 's/^-- RUNS ON:[[:space:]]*//' | awk '{print $1}')
  if [[ "$runs_on" == both || "$runs_on" == cloud ]]; then
    "${PSQL[@]}" -d "$DB" -1 -f "$f" \
      -c "INSERT INTO public.schema_migration (version, name, runs_on, status) VALUES ($version, '$name', '$runs_on', 'applied')"
  else
    "${PSQL[@]}" -d "$DB" -c "INSERT INTO public.schema_migration (version, name, runs_on, status) VALUES ($version, '$name', '$runs_on', 'not_for_this_server')"
  fi
done
# Supabase's own login table (auth.users), which only a Supabase project has: the columns the database reads, as
# sql_test/50_cloud_customers.sql makes it. dev-cloud.int.ts adds a row when an email code is entered, as Supabase does.
"${PSQL[@]}" -d "$DB" -c "CREATE TABLE IF NOT EXISTS auth.users (id uuid PRIMARY KEY, email text UNIQUE, email_confirmed_at timestamptz)" \
                      -c "GRANT SELECT ON auth.users TO fasolya_api"
# Supabase's Vault, which only a Supabase project has (it holds each business's payment secret, ONLINE PAYMENT GATEWAY RULE):
# the parts the payment-gateway function uses, with Supabase's own names, unencrypted, only on this computer. It holds only
# the providers' published test logins that the tests save. Why: the tests then run the function's own code, save included.
"${PSQL[@]}" -d "$DB" <<'SQL'
CREATE SCHEMA IF NOT EXISTS vault;
CREATE TABLE IF NOT EXISTS vault.secrets (id uuid PRIMARY KEY DEFAULT gen_random_uuid(), name text UNIQUE, description text NOT NULL DEFAULT '',
  secret text NOT NULL, created_at timestamptz NOT NULL DEFAULT now(), updated_at timestamptz NOT NULL DEFAULT now());
CREATE OR REPLACE VIEW vault.decrypted_secrets AS SELECT id, name, description, secret, secret AS decrypted_secret, created_at, updated_at FROM vault.secrets;
CREATE OR REPLACE FUNCTION vault.create_secret(new_secret text, new_name text DEFAULT NULL, new_description text DEFAULT '') RETURNS uuid
LANGUAGE sql AS $$ INSERT INTO vault.secrets (secret, name, description) VALUES (new_secret, new_name, new_description) RETURNING id $$;
CREATE OR REPLACE FUNCTION vault.update_secret(secret_id uuid, new_secret text DEFAULT NULL, new_name text DEFAULT NULL, new_description text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$ UPDATE vault.secrets SET secret = COALESCE(new_secret, secret), name = COALESCE(new_name, name),
  description = COALESCE(new_description, description), updated_at = now() WHERE id = secret_id $$;
SQL
# the starting businesses, inserted as the database owner like the database tests do (NO DUMMY DATA RULE: only what no
# function makes); everything else the tests make through the real functions
"${PSQL[@]}" -d "$DB" -f sql_test/00_test_helpers.sql -f sql_test/01_two_businesses.sql
"${PSQL[@]}" -d "$DB" -c "UPDATE public.staff SET password_hash = extensions.crypt('$WAITER_PASSWORD', extensions.gen_salt('bf'))
                           WHERE username = 'waiter'"
echo "fasolya_dev_cloud is ready: export FASOLYA_DEV_CLOUD_URL='postgres://$PGUSER@$PGHOST:$PGPORT/$DB'"
