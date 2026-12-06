// shop-pc/server/src/database/database-watch.ts — on a Windows shop PC, the program starts PostgreSQL again when it stopped (CLAUDE.md
// section 2, Installation and pairing). Every 10 seconds it looks whether the database answers; if not, it tells Windows to
// start its service, until it answers again. Each time, the developer's log gets DATABASE_RESTARTED, once it answers.
// Windows is the judge of whether it stopped: it refuses to start a service that runs or is starting, and that changes nothing.
// Why: nothing else does. Example: an antivirus ended postgres.exe on a Friday at 8 pm; no tablet could send an order until
// someone restarted the PC. Why not the service's own recovery actions: they look only at a service that crashed, and
// PostgreSQL's (pg_ctl) reports a normal stop when postgres.exe is ended under it.
// Linux: systemd does it (shop-pc/installer/deb/fasolya-postgres-restart.conf).
export function watchDatabase(opts: {
  /** rejects when the database does not answer */
  answers: () => Promise<unknown>;
  /** asks Windows to start the service; rejects when it runs already or cannot be started */
  start: () => Promise<unknown>;
  /** the developer's log (errorlog.ts); false while the PC has no business to log it for: asked again at the next look */
  warn: (at: Date) => Promise<boolean>;
  everyMs?: number; log?: (m: string) => void }) {
  const say = opts.log ?? ((m: string) => console.log(`database: ${m}`));
  let busy = false, away: Date | null = null, stopped = false;
  const restarted: Date[] = [];   // not in the developer's log yet
  let mine = false;
  async function look() {
    if (busy || stopped) return;
    busy = true;
    try {
      const up = await opts.answers().then(() => true, () => false);
      if (stopped) return;
      if (!up) {
        if (!away) say("does not answer");
        away ??= new Date();
        await opts.start().then(() => { mine = true; say("had stopped: started again"); }, () => undefined);
        return;
      }
      if (away) say("answers again");
      if (away && mine) restarted.push(away);
      away = null; mine = false;
      while (restarted.length && await opts.warn(restarted[0])) restarted.shift();
    } catch (e) { say(`not logged yet: ${(e as Error).message}`); } finally { busy = false; }
  }
  // the first look after 10 seconds: when the PC is switched on, Windows starts PostgreSQL by itself
  const timer = setInterval(() => void look(), opts.everyMs ?? 10_000);
  timer.unref();
  return { stop() { stopped = true; clearInterval(timer); } };
}
