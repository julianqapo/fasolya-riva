# The shop PC's installer and updates (`shop-pc/installer/`)

Built 2026-12-01 (CLAUDE.md section 2, Installation and pairing; Releases and updates). One file per system puts
PostgreSQL and the shop PC program (`shop-pc/server/`) on the shop's computer as services that start with it; after that,
new versions arrive by themselves, signed, and install when the owner taps Update now.

**Not tried yet on a real Windows PC or a real Linux mini-PC.** The parts were tested on a Mac (below); the first install
on each system is the next test. The macOS `.pkg` is later (CLAUDE.md: Windows and Linux first).

## What each system gets

| | Windows (`Fasolya-Setup-<version>.exe`) | Linux (`fasolya-shop-pc_<version>_<amd64\|arm64>.deb`) |
|---|---|---|
| Program files | `C:\Program Files\Fasolya`: Node.js, PostgreSQL 17, the launcher `run.mjs`, `release-key.pub`, `install.env`, WinSW (`FasolyaService.exe`) | `/usr/lib/fasolya`: Node.js, `run.mjs`, `release-key.pub`, `install.env` |
| Data | `C:\ProgramData\Fasolya`: `versions\`, `config.env`, `pgdata\`, `logs\`; only SYSTEM and administrators may open it | `/var/lib/fasolya`: `versions/`, `config.env`, `logs/`; only the `fasolya` user may open it |
| PostgreSQL | its own service `FasolyaPostgreSQL`, port 54320, this computer only; started again by our program when it stops | the system's PostgreSQL (a dependency; its fixes after an update, below); started again by systemd when it stops (`fasolya-postgres-restart.conf`) |
| The program | the Windows service `Fasolya` (WinSW), restarted on failure; firewall rules for its ports (TCP 80, 443; UDP 5353). Port 3400 is the setup page on this computer only and is not opened | the systemd service `fasolya`, its own user (in `lp` for USB printers), allowed ports 80 and 443 |
| Never sleeps | the program sets Windows' power settings at every start (`shop-pc/server/src/computer/awake.ts`) | `/lib/systemd/sleep.conf.d/fasolya.conf` |
| Right time | the program turns automatic time on at every start (`shop-pc/server/src/computer/clock.ts`) | `systemd-timesyncd` (a dependency), turned on by the package |
| Runtime pieces (below) | `C:\Program Files\Fasolya\runtime` | `/var/lib/fasolya/runtime` |

- **PostgreSQL is always installed, also for a business on the cloud (owner, 2026-12-01).** Why: the shop PC then keeps
  its own database ready, so "Switch to the shop PC" never needs a second install. Example: a cloud restaurant with a
  printer PC decides in March to work offline; with no PostgreSQL on that PC someone would have to reinstall it first,
  on the day.
- **The PC never sleeps (owner, 2026-12-02):** not unused, not with its lid closed, not on battery; the screen may turn off
  and a person may shut it down. Why: nobody touches the shop PC while everyone works on tablets, so it looks unused; asleep,
  it answers no tablet and prints nothing. Example: Riva closes her laptop's lid under the counter at 17:00, and every tablet
  shows "server offline". Why Windows at every start: a power tool or a person may change it back. The cost: in a power cut
  a laptop works until its battery is nearly empty. On Windows the settings stay after uninstalling.
- **The PC sets its own time (owner, 2026-12-02; LOCAL CLOCK RULE, design notes):** also when it is years wrong, which Windows
  alone does not correct past 15 hours. Why: every bill gets its time from this clock. Example: a PC with an empty clock
  battery wakes up in 2020 after a power cut, and "today" shows no sales. When it stays wrong (no internet time allowed on
  that Wi-Fi), the owner sees a line in the app. On Windows the settings stay after uninstalling.
- **Why the passwords are in `config.env`, not on the service's command line:** anyone on the PC can list a running
  program's command line; only the program's own user (or administrators) can open its data folder.
- **The installer checks the PC first** (4 GB of memory, 64 GB on an SSD) and warns "This PC is too weak"; the person may
  still go on. Windows checks memory, the disk's size and whether it is an old hard disk.
- **Setup brings Microsoft's Visual C++ files (owner, 2026-12-03):** Windows' PostgreSQL cannot start without them, and a clean
  Windows does not have them. Setup runs Microsoft's own installer (`vc_redist.x64.exe`, inside Setup.exe, so no internet is
  needed) silently before it touches anything else; on a PC that has them nothing changes. Windows refusing them shows its own
  message with Windows' code, and a shop PC that already works was not stopped. Why: Example: Riva runs Setup on a new mini-PC;
  `VCRUNTIME140.dll` is missing, the database cannot be made, and Setup fails every time she runs it. Uninstalling Fasolya
  leaves them: other programs use them too.
- **Setup waits until the program has closed (2026-12-04):** run again on a working Windows PC, or uninstalling, it stops the service with
  WinSW's `stopwait`, then PostgreSQL, and only then replaces or deletes files. Why: plain `stop` returns at once. Example: Riva
  runs a newer Setup; our program is still closing, and Windows shows "Error opening file for writing".
- **A Setup that stopped goes on when it is run again (2026-12-03):** the passwords are made and saved in `config.env` first, before
  anything uses them; Windows' database is made in `pgdata.new` and only named `pgdata` once it is whole; and `config.env` is written
  beside the old one, forced to the disk and swapped in, so a power cut never leaves half of it. Why: the password was saved last.
  Example: on Adam's slow PC the first start took two minutes and Setup stopped; run again, as its message said, it found a database
  nobody had the password of, every time.
- **On Windows the database is made with the rights of the person running Setup, for that moment only (2026-12-04):** PostgreSQL's
  `initdb` gives up its administrator's rights before it starts, and the data folder answers only SYSTEM and administrators. So
  `first-run.ts` gives that person `pgdata.new` and the password's file only, never the data folder itself (`config.env` holds every
  password); afterwards the password's file is deleted, the folder goes to the database service's account, and the person's right is
  taken away again. People and accounts are named by Windows' own ids (`S-1-5-20`), since their names are translated.
  Why: without it `initdb` was refused its own folder, and Setup failed on every Windows PC. Example: Riva runs Setup on a new
  mini-PC; "Permission denied", every time, also when run again.
- **On Linux, root writes nothing in the program's folder and runs nothing from it (2026-12-03):** `/var/lib/fasolya` belongs to the
  program's own user, so the package's install and the PostgreSQL helper write there as that user (`runuser`; `first-run.ts`: goOnAs),
  and the setup runs from `/usr/lib/fasolya`, which only root can change. Why: whoever breaks into the program must not get the
  whole computer. Example: they make the helper's answer file a link to `/etc/shadow`; at the next Update now root overwrote that
  file and gave it to them.
- Running Setup again repairs: the database, its passwords and the business's data stay. Uninstalling removes the program
  and its services and asks before deleting the data (changes that never reached the cloud would be lost).

## The files

- `build.ts`: builds everything for one version: each platform's update package (`fasolya-shop-pc-<v>-<platform>.tar.gz`:
  the program, its packages for that system, the staff app's files, the migrations, the first-run setup), `Setup.exe`
  (makensis, `fasolya.nsi`), the two `.deb`s (dpkg-deb, `deb/`), and `files.json` (each file's size and SHA-256).
  Node.js, PostgreSQL and WinSW are pinned to one version and checked against a known SHA-256 before use (`pins.json`;
  Node.js against nodejs.org's own list; the Visual C++ files against the SHA-256 in Microsoft's own address). Why: a changed download must never reach every shop's PC.
  The program's npm packages are exactly those of the repo's `package-lock.json`, the ones the tests ran on (2026-12-03;
  `installPackages`); a changed one, or one not on the list, stops the build. Why: npm took the newest of that day. Example: on the
  day this was fixed, a release would have shipped supabase-js 2.120.0, while every test ran on 2.119.2.
  `FASOLYA_CLOUD_URL=… FASOLYA_CLOUD_KEY=… node shop-pc/installer/build.ts <version> [outDir]`, after
  `npm run build:staff`.
- `first-run.ts`: the first setup, run by the installer as administrator: PostgreSQL (Windows: its own folder and
  service), the database `fasolya` with every local migration, the program's login, `config.env`, the first version's
  folder, and on Windows the services and firewall rule. It may run again and keeps what is there.
- `run.mjs`: the launcher, the one thing the service starts; it never changes with an update (below).
- `fasolya.nsi`, `deb/`: the Windows installer (Arabic and English) and the Linux package's scripts and services
  (`fasolya.service`; `fasolya-postgres-fixes.path`, `.service` and `postgres-fixes.sh`; `51fasolya-postgres`;
  `fasolya-sleep.conf`; `fasolya-postgres-restart.conf`).
- `release-key.ts`: makes the release key once (below).

## How an update reaches a shop PC

1. The release workflow (`.github/workflows/release.yml`) builds the version, uploads each update package (and the
   installers, below) to the Storage bucket `releases` (migration 0188: anyone may read, only the workflow writes), and adds the version to
   `releases.json` with each file's SHA-256, then signs the list (`releases.json.sig`, Ed25519; `scripts/release/publish.ts`).
2. The program checks the list every hour (`shop-pc/server/src/updates/updates.ts`; the first check a minute after it starts). It
   refuses a list not signed with the key in `release-key.pub` (UPDATE_BAD_SIGNATURE) and a package whose SHA-256 is not
   the listed one (UPDATE_BAD_PACKAGE). It never takes a version older than its own, unless its own is withdrawn
   (`shop-pc/server/src/updates/releases.ts: chooseVersion`).
3. It downloads and unpacks the package beside the running version (`versions/<v>`), beside the program's own work, so orders and
   printing go on meanwhile. A download may take as long as it needs: it is given up only when nothing arrives for a minute
   (CLOUD_UNREACHABLE on the card), and tried again from the start at the next hour's check. Why: with 10 minutes in all, a shop whose
   internet needed 15 was cut off every hour and never got a new version. It then waits for the owner's **Update now** (Settings → Business, on the shop PC's own address), at
   any hour and for as long as it takes: nothing installs by itself (owner, 2026-12-03). A line on every screen tells the owner
   it is downloaded (`apps/staff/app/update-notice.tsx`); the card shows this PC's version and the next one. A newer version
   replaces one nobody installed, so downloads never pile up.
   - What keeps it from being saved is told as what it is, on the card and on the setup page of a PC too old to copy the business:
     less than 500 MB free, or a disk that fills while unpacking, is UPDATE_DISK_FULL (the room is looked at before the download,
     and what was half unpacked is taken away); files that cannot be written for any other reason are UPDATE_NOT_SAVED. On
     Windows an antivirus holds new files for a moment, so the last step, the rename, is tried again every second for a minute
     (`releases.ts: renameWhenFree`, which Setup uses too). The next hour's check tries again by itself.
     Why: every one of these was UPDATE_BAD_PACKAGE or "Something went wrong". Example: Riva's disk is full of old videos; the
     card said the update was damaged, so Riva waited for Fasolya, and the same file was downloaded again every hour.
   A new PC whose program is too old to copy the business (PC_OLDER) has no
   owner's login yet: its setup page shows Update now to whoever sits at it (docs/staff/setup/README.md). (Replaced 2026-12-03: it installed by itself at 4 am.)
4. To install, it writes `versions/next` and stops with exit code 75 (the same code with no `versions/next` starts the same
   version again: a PC given to another business, shop-pc/server/README.md, step 7). The launcher starts the new version; the new
   version runs its migrations at start. Fully started and 2 minutes on, the program writes its number in `versions/works`
   (`updates.ts: markWorks`). If it stops before that (a failed migration, a crash), the launcher goes back to the version
   before and writes it into `versions/bad.json`; the updater skips that version for 20 hours.
   Why the program says it, in a file: the launcher once took 2 minutes of running for working and remembered it only in
   memory. Example: the database took 2.5 minutes to answer, then the migration failed; the PC started the broken
   version again all morning instead of going back.
   When the next version starts, every older one but the one before it is deleted, only if that one said it works.
   Why keep the one before: going back must never need a download.
   **A power cut during an update** never leaves the PC with nothing to run (`run.mjs`): each note in `versions/` is written
   beside the old one, forced to the disk and swapped in; a `current` that still cannot be read, or names a folder that is
   gone, is put right with the last version that worked, else the one before, else the newest here; power lost in the middle
   of a switch keeps the version to go back to; and a version whose own Node.js is damaged goes back like one that crashes.
   Why: `current` was written over the old one. Example: the power goes out in that moment; the note is empty, and
   every tablet says "server offline" although both versions are on the disk.
5. **Going back** (CLAUDE.md, Going back): the workflow's "withdraw" marks a version in `releases.json` and signs it
   again; every PC on that version downloads the newest one not withdrawn and tells the owner in red "This version has a problem. Go
   back…"; their Update now takes it back. Why not by itself: the PC stops for seconds, and only the owner knows when it may.

## Where a shop downloads the installer (owner, 2026-12-01)

From the same bucket: `<project>/storage/v1/object/public/releases/Fasolya-Setup-<version>.exe` (Windows),
`fasolya-shop-pc_<version>_amd64.deb` and `_arm64.deb` (Linux). Each version's entry in `releases.json` lists its installers
(`installers`, with size and SHA-256), so the newest one not withdrawn can be found without guessing; the shop PCs ignore
them. Setup.exe is code-signed before it is uploaded, and its SHA-256 is taken after signing (`publish.ts`).
**Owners find them on fasolya.com:** **Download** in the top bar (on a phone, on Home; also in the restaurant's card on The apps, on `restaurant.fasolya.com`'s login page, and in the staff app's Settings, Shop PC) reads this list and links to the newest version's installers
(docs/website/restaurant/README.md, Download). Why: before it, no page linked to them, so an owner had to be sent the address.
Why Supabase and not a GitHub release: the repo was private then, so a shop could not download from GitHub (it is public
now; the installers stayed in Storage). Example: Riva's
restaurant opens the link and gets GitHub's "page not found".
**The owner sets once:** the project on Supabase Pro, and in the dashboard, Storage → Settings, the upload size limit
raised above the installers' size (about 95 MB now; 200 MB leaves room). Without it the upload of Setup.exe is refused and
the release stops before the list names the version, so no shop PC sees a half-published release.
(Replaced: the installers on the version's GitHub release, while Storage refused files over 50 MB.)

Why the release must keep every function input of the version before (CLAUDE.md, Going back): a PC back on that version
still sends them. The workflow refuses a release that removes or renames one, or adds one without a default
(`scripts/release/inputs-kept.ts`, against the last release's `11_input_list.sql`).

## The release key (once, by the owner of Fasolya)

`node shop-pc/installer/release-key.ts` writes the public half to `shop-pc/installer/release-key.pub` (commit it) and
prints the private half once, to paste into the GitHub secret `RELEASE_SIGNING_KEY` of the `release` environment. It is
never written to a file. Why the owner: the private half can make every shop PC install anything; if it leaks, every shop
PC must be installed again with a new public half (CLAUDE.md, Known risks). `build.ts` refuses to build without the
public half.

The workflow also needs, in GitHub: the environments `dev` (secret `FASOLYA_DEV_DB_URL`; also used by
`.github/workflows/dev-database.yml`, which migrates the development database on every push to `dev` that changes the
database, and uploads the cloud functions to the development project when `dev` holds `SUPABASE_ACCESS_TOKEN` too) and `release` (the owner as its
required reviewer; secrets `RELEASE_SIGNING_KEY`, `SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_ACCESS_TOKEN` (a Supabase personal access token,
which uploads the cloud functions), later `FASOLYA_PROD_DB_URL` and the
Windows code-signing certificate `WINDOWS_SIGNING_CERT_P12_BASE64` and `WINDOWS_SIGNING_CERT_PASSWORD`), and the
variables `FASOLYA_CLOUD_URL`, `FASOLYA_CLOUD_KEY`, `NEXT_PUBLIC_VAPID_PUBLIC_KEY` (later `FASOLYA_PROD_PROJECT_REF`, the
production project's id, for its cloud functions).

## Node.js and PostgreSQL updates (built 2026-12-01)

CLAUDE.md section 2, Upgrading PostgreSQL itself. Why: a shop PC that never gets their security fixes stays open to a known
hole; one that gets them at a random hour restarts the database in the middle of dinner. Example: PostgreSQL 17.13 fixes a
security hole; release 1.4 is built on it, and every Windows shop moves to it with its next Update now, in a few seconds.

- **Runtime pieces.** `build.ts` also makes, per platform, a package of the pinned Node.js (`fasolya-node-<v>-<platform>`)
  and, for Windows, of PostgreSQL's program files (`fasolya-postgres-<v>-win32-x64`, without pgAdmin, StackBuilder and the
  developer files). Each version folder says in `runtime.json` which ones it runs on, and the signed `releases.json` lists
  each piece with its SHA-256 (`runtime`). `publish.ts` uploads a piece once: one already in the bucket with the same files inside is
  kept and listed as it is, one with other files inside is refused, before anything is uploaded. Why the files and not the
  package's bytes: a package records when it was packed. Example: release 1.0.1 stopped at the same Node.js 24.23.0, packed a day later. Every file is checked to be under 50 MB (Storage's limit); measured: Node.js 35–45 MB, PostgreSQL
  about 40 MB. Why apart from the version's package: they change once in many releases, so a PC downloads each only once.
- **Downloaded with the version.** The updater fetches the pieces a new version names and the PC does not have, checks
  them like the package (UPDATE_BAD_PACKAGE when the list lacks one or the bytes differ), and the version is ready only
  once they are there (`updates.ts`).
- **Node.js:** the launcher starts each version with the Node.js it names, or its own when the PC does not have it
  (`run.mjs: nodeFor`). The launcher itself stays on the installer's Node.js; it changes only with Setup or the `.deb`.
  Why: the launcher is what goes back from a broken version, so it never changes with one.
- **PostgreSQL on Windows** (`shop-pc/server/src/database/postgres-windows.ts`): a version that names another PostgreSQL than the
  one running, when it starts (so at Update now), asks Windows what the service `FasolyaPostgreSQL` runs, stops PostgreSQL,
  points the service at the new program files (the data folder stays), starts it and waits for it. If any of it fails, the old
  files are put back, the service is always started again and the shop keeps working on them; that PostgreSQL is not tried
  again for 20 hours and Settings shows UPDATE_POSTGRES_FAILED. A service Windows cannot describe is never stopped. A big
  version (17 → 18) is never switched here.
  Why Windows is asked and no note is kept (replaced 2026-12-03: `postgres-current.json`): a note can be out of date. Example:
  Riva installs Fasolya again over her kept data; the note named a folder that was gone, so at the next release PostgreSQL was
  stopped, both the new and the old refused to start, and every tablet waited until someone restarted the PC.
- **PostgreSQL on Linux:** apt's automatic updates leave it alone (`/etc/apt/apt.conf.d/51fasolya-postgres`). Once a
  new version works, 2 minutes after the owner's Update now (`main.ts`), the program writes a request file; a root helper watching it
  (`fasolya-postgres-fixes.path`) runs `postgres-fixes.sh`, which installs the fixes of the PostgreSQL packages on the PC and
  reports back; a failure shows UPDATE_POSTGRES_FAILED for two days. Why then: PostgreSQL
  restarts for a few seconds, so it belongs to the moment the owner chose, and the new version's migrations are done by then.
  No internet then: nothing is reported, the next update tries again. (Replaced 2026-12-03: every night at 4:30.) Removing the package gives PostgreSQL back to apt.
- **Cleaning up:** a runtime piece is deleted once no kept version names it, never the PostgreSQL the Windows service runs
  now (Windows is asked; while it does not answer, no PostgreSQL is deleted), and never a folder fetched in the last 10 minutes (the updater may be writing it).

## Known gaps

- On a new install, another program holding port 3400 keeps the setup page from opening until that program is closed (a PC
  already paired works on: shop-pc/server/README.md, `FASOLYA_PORT`).
- Setup on a clean Windows (no Visual C++ files yet) was built on a Mac and not run: the first install on a new PC shows it.
- The database made by Setup's person (rights above) was tested with stand-ins for Windows' `icacls` and `whoami` and a real
  PostgreSQL on a Mac: the first install on a real Windows PC shows it. Run Setup there as an ordinary person who types an
  administrator's password, too: then Windows runs it as the administrator.
- Not tried on a real Windows PC or Linux mini-PC: the PostgreSQL switch was tested with a stand-in for the Windows service
  manager, the Linux package's scripts with stand-ins for the system's commands.
- PostgreSQL started again was tried with a real PostgreSQL ended by force on a Mac, not with Windows' service manager or
  systemd: end `postgres.exe` in the Task Manager (Linux: `sudo pkill -9 -o postgres`) and see a tablet work again within a minute.
- Never sleeping was not tried on a real PC: leave a Windows laptop alone for an hour, then close its lid, and see that a
  tablet still works; the same on the Linux mini-PC.
- The clock was not tried on a real PC: set its date to 2020, restart it, and see that it corrects itself within minutes.
- Until the owner has a code-signing certificate, Windows shows "unknown publisher" for Setup.exe.
- Setup.exe's logo (its icon, its pages, the desktop shortcut; owner, 2026-12-22) is not yet seen on a real Windows PC, in English and Arabic. A PC
  installed before keeps the browser's icon on its shortcut until the newer Setup.exe is run on it once (its data is kept): an update
  of the program never touches the desktop. `.github/workflows/setup.yml` builds the script on every push that changes it.
- Stopping the service (the computer shuts down, Setup run again, uninstall) lets the program finish the tickets being
  printed, at most 30 seconds, and the launcher ends with it (`run.mjs`). On Windows the service manager's stop (WinSW's
  Ctrl+C) must reach the program for that: not tried on a real Windows PC. Stop the service "Fasolya" while a ticket prints,
  and see that it prints whole, once, and that the service stops within seconds, not after 40.

## Tests

`run.test.ts` (the launcher: swap, going back, deleting only once the new one works, restarts, ending with the program when the computer shuts down, a power cut at every step of an update, a full disk, each version's Node.js,
cleaning up runtime pieces),
`build.test.ts` (the tested packages for each system, and a changed one refused; needs internet),
`linux-root.test.ts` (the Linux package's scripts: root writes nothing in the program's folder; the change of user itself on Linux
where sudo asks no password, as in the release workflow),
`setup.test.ts` (Setup's script: the Visual C++ files before everything else, the program closed before its files are replaced, its words in Arabic and English),
`first-run.int.test.ts` (the database, its login and config.env, run twice; the whole Windows setup on a real PostgreSQL of its own,
stopped at every step and run again, with stand-ins for Windows' own commands; needs `FASOLYA_TEST_ADMIN_URL`),
`shop-pc/server/src/updates/releases.test.ts`, `updates.test.ts` (signature, package check, slow internet, a week in which nothing installs by itself,
Update now, also on a PC that does not work yet, withdrawn, a bad version skipped, downloads not piling up, the Node.js a version names, unpacking without holding the program up), `postgres-windows.test.ts` (switched, put back and running
after a failure at any step, installed again over kept data,
skipped for 20 hours, never a big version), `scripts/release/publish.test.ts`, `inputs-kept.test.ts`.
Tried by hand on a Mac (2026-12-02): an installed layout with the launcher running 0.9.0, a signed list with 0.9.1 served
locally; the updater downloaded and unpacked 0.9.1, the Settings card showed it, Update now started
it, and since it was a Linux package it failed at once, so the launcher went back to 0.9.0 and set 0.9.1 aside.
