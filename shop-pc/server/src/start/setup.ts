// shop-pc/server/src/start/setup.ts — makes the server program's own database login at install (LOGIN TRY LIMIT RULE: "the
// login servers' own database logins are made members of it at setup (their passwords are never in a migration)").
// fasolya_server is NOINHERIT: connected, it can do nothing until a request switches to a login role (db.ts), so a
// mistake in the program can never act with more than the logged-in person's rights. It is a member of exactly:
//   - authenticated: every staff request (RPC ONLY RULE: "the local server creates it at install and runs every staff
//     request as it");
//   - fasolya_login: the login check (check_staff_password);
//   - fasolya_local_server: what the program does itself on its own database, e.g. writing a failed call to the
//     developer's error log (log_system_error, 0155: WHO LOGS A FAILED ACTION).
// Called by the installer, and by scripts/dev-setup.sh while developing.
import { openClient } from "../database/db.ts";

export async function createServerLogin(adminUrl: string, password: string): Promise<void> {
  if (password.length < 24) throw new Error("the server login's password must be at least 24 characters");
  const client = openClient(adminUrl);
  await client.connect();
  try {
    const quoted = (await client.query("SELECT pg_catalog.quote_literal($1) AS q", [password])).rows[0].q;
    const exists = (await client.query("SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'fasolya_server'")).rowCount;
    // a role's password cannot be a parameter in CREATE/ALTER ROLE; quote_literal makes it one safe literal
    await client.query(`${exists ? "ALTER" : "CREATE"} ROLE fasolya_server LOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOBYPASSRLS PASSWORD ${quoted}`);
    await client.query("GRANT authenticated, fasolya_login, fasolya_local_server TO fasolya_server");
  } finally {
    await client.end();
  }
}
