# Staff service (`shared/services/staff.ts`)

What it is for: the Staff page's people and permissions (`StaffDb`): `load` (staff, access_list, access_permission; the
owner holds every permission), `add` (add_staff), `update` (update_staff: a kept password is sent as null, is_admin is
never sent), `setPermission` (set_staff_permission). `passwordProblem` checks the STAFF PASSWORD RULE before sending.
`supabase/staff.ts` and `mock/staff.ts`, both tested.
