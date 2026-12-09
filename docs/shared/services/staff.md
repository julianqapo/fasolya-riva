# Staff service (`shared/services/staff.ts`)

What it is for: the Staff page's people and permissions (`StaffDb`): `load` (staff, access_list, access_permission; the
owner holds every permission), `add` (add_staff), `update` (update_staff: a kept password is sent as null, is_admin is
never sent), `setPermission` (set_staff_permission), `holds` (whether one staff member holds a permission now, the owner all, as
fn_has_permission answers it, in plain reads the shop PC answers too: the Bill page shows Write-off only to a login that
holds corrections, the one write-off permission: ONE WRITE-OFF PERMISSION RULE, 0261), `allowed` (every permission with its name in four languages, and the codes one staff member holds now,
the owner all: what every staff page fades and names, docs/staff/not-allowed.md). `passwordProblem` checks the STAFF PASSWORD RULE before sending.
`supabase/staff.ts`, tested on real rows in `supabase/staff.int.test.ts`: Riva's owner hires a new waiter on the
development shop PC database, gives and takes a permission, keeps the password on a change, suspends and removes them
(NO DUMMY DATA RULE). The password check: `staff.test.ts`. No pretend version.
