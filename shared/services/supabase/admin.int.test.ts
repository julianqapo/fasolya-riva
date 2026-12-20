// shared/services/supabase/admin.int.test.ts — the admin app's service (supabase/admin.ts) on real rows (NO DUMMY DATA RULE):
// an admin logs in with an email code, reads the counts, the businesses, the shop PCs, the errors, the alerts and the
// backups, adds a month by hand and takes it back, adds and switches off an admin, adds and removes an alert email.
// Skipped for now, with its reason: the admin functions (0383, 0384) are not on the development database until the owner
// pushes them (CLAUDE.md section 2: a push to main runs the new migrations there), and an admin's login needs an email code
// (fn_admin_login reads the code from the login itself), which this test cannot receive yet. The database side of every
// function is tested in sql_test/ and sql_test/attack/ (the database's own tests); this file is where the service's
// mapping is tried on the development database once both are there.
import { test } from "node:test";

const WHY = "the admin functions are not on the development database yet, and an admin login needs an email code";

test("an admin reads every business, shop PC, error, alert and backup through the service", { skip: WHY }, () => {});
test("an admin adds a month by hand, a Try again with the same key adds it once, and takes it back", { skip: WHY }, () => {});
test("an admin adds and switches off an admin, never themself, and adds and removes an alert email", { skip: WHY }, () => {});
test("a login that is not an admin is refused with NO_PERMISSION, and a change with an old code with ADMIN_CODE_NEEDED", { skip: WHY }, () => {});
