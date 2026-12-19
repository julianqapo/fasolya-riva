// shared/services/supabase/db-turn.int.ts — the database test files take turns on the development databases. `npm test` loads it
// in every test file's process (package.json: --import); a *.int.test.ts file run with a development database set waits here until
// no other one is running, and holds its turn until its process ends. Every other file runs at once, as before.
// Why: every database test file works on the same business (Riva, id_business 1), and one file changing her for a moment broke
// another file's request in that moment. Example: one file locked her shop PC for a second (business_sync.is_lockdown_mode) and
// 29 tests of another file were refused SYNC_LOCKDOWN (2026-12-19). Two sessions running the tests at once take turns the same way.
const url = process.env.FASOLYA_DEV_DB_URL ?? process.env.FASOLYA_DEV_CLOUD_URL;
if (url && /\.int\.test\.[cm]?[jt]s$/.test(process.argv[1] ?? "")) {
  let turn: import("pg").Client | undefined;
  try {
    // pg is this package's own (shared/services/package.json), never the shop PC's copy that npm happened to put at the top
    const { default: pg } = await import("pg");
    turn = new pg.Client({ connectionString: url, connectionTimeoutMillis: 10_000 });
    turn.on("error", () => undefined);   // the connection lost later: the file's own tests say what is wrong
    await turn.connect();
    await turn.query("SET statement_timeout = 0");   // waiting for the turn is no slow query
    // a key of its own: the app's locks are a business id, or the hash of another name
    await turn.query("SELECT pg_catalog.pg_advisory_lock(pg_catalog.hashtextextended('fasolya database tests take turns', 0))");
    // the turn never keeps the process alive: it ends after the file's last test, and PostgreSQL frees the lock with the connection
    (turn as unknown as { connection: { stream: { unref(): void } } }).connection.stream.unref();
  } catch {
    // no database answering: the file runs anyway, and its own tests say so (or skip)
    await turn?.end().catch(() => undefined);
  }
}
export {};
