#!/usr/bin/env bash
# shop-pc/server/scripts/dev-setup.sh — builds the development shop PC database on THIS computer (DEVELOPMENT DATABASE
# RULE, CLAUDE.md section 4): "fasolya_dev", built from every local migration by the server's own migration runner, with
# the made-up test businesses of sql_test/01_two_businesses.sql (Riva and Adam, the same ids), a password for each
# waiter, and the server program's own database login. Never real data, never another computer.
#
# Usage: npm run dev-setup -w @fasolya/shop-pc-server        (DROPS and rebuilds fasolya_dev every time)
# Needs: psql, a local PostgreSQL. Connection from the PG* variables; defaults to 127.0.0.1:54329, user postgres.
set -euo pipefail
cd "$(dirname "$0")/../../.."
export PGHOST="${PGHOST:-127.0.0.1}" PGPORT="${PGPORT:-54329}" PGUSER="${PGUSER:-postgres}"
case "$PGHOST" in
  127.0.0.1|localhost|::1) ;;
  *) echo "Refusing to run: PGHOST=$PGHOST is not this computer. The dev database is built only here." >&2; exit 1 ;;
esac
DB=fasolya_dev
PSQL=(psql -X -q -v ON_ERROR_STOP=1)
# made-up development passwords: this database holds test data only, on this computer only
SERVER_PASSWORD="${FASOLYA_DEV_SERVER_PASSWORD:-dev-only-server-login-password-2026}"
WAITER_PASSWORD="Waiter#2026"

"${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $DB" -c "CREATE DATABASE $DB"
"${PSQL[@]}" -d "$DB" -c "ALTER DATABASE $DB SET app.origin = 'local'" -c "ALTER DATABASE $DB SET timezone = 'UTC'"

ADMIN_URL="postgres://$PGUSER@$PGHOST:$PGPORT/$DB"
node --input-type=module -e "
  import { migrate } from './shop-pc/server/src/database/migrate.ts';
  import { createServerLogin } from './shop-pc/server/src/start/setup.ts';
  const done = await migrate('$ADMIN_URL', 'sql/migrations');
  console.log('migrations applied:', done.length);
  await createServerLogin('$ADMIN_URL', '$SERVER_PASSWORD');
"
# the test businesses, inserted as the database owner like the database tests do (test data, never through a real flow)
"${PSQL[@]}" -d "$DB" -f sql_test/00_test_helpers.sql -f sql_test/01_two_businesses.sql
"${PSQL[@]}" -d "$DB" -c "UPDATE public.staff SET password_hash = extensions.crypt('$WAITER_PASSWORD', extensions.gen_salt('bf'))
                           WHERE username = 'waiter'"

cat <<EOF

fasolya_dev is ready. Start the shop PC server for Riva with:

  FASOLYA_DB_URL='postgres://fasolya_server:$SERVER_PASSWORD@$PGHOST:$PGPORT/$DB' \\
  FASOLYA_SLUG=riva FASOLYA_TYPE=restaurant npm run start:shop-pc

Then open http://riva.local.localhost:3400 and log in as waiter / $WAITER_PASSWORD
(build the staff app first: npm run build:staff).
EOF
