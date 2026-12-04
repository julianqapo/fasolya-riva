#!/bin/sh
# shop-pc/installer/deb/postgres-fixes.sh — installs the fixes of the PostgreSQL packages this PC has (a small update, e.g.
# 17.2 → 17.3; never a big one: apt keeps postgresql-17 on 17), when the program asks, after an update (fasolya-postgres-fixes.path).
# PostgreSQL restarts in a few seconds and the tablets reconnect by themselves. The result goes back to the program
# (postgres-fixes-result.json), which shows UPDATE_POSTGRES_FAILED in Settings when it failed.
# Why not apt's own automatic updates: they install at the hour apt picks, so PostgreSQL could restart at 9 pm on a Friday;
# 51fasolya-postgres keeps them away from PostgreSQL. No internet then: nothing is reported, the next update tries again.
set -u
DATA=/var/lib/fasolya
rm -f "$DATA/postgres-fixes-request"   # first, so the request does not fire again while this runs
export DEBIAN_FRONTEND=noninteractive
apt-get update -qq || exit 0
pkgs=$(dpkg-query -W -f='${db:Status-Abbrev} ${Package}\n' 'postgresql*' 'libpq5' 2>/dev/null | awk '$1 == "ii" { print $2 }')
ok=true
if [ -n "$pkgs" ]; then
  # shellcheck disable=SC2086
  apt-get install -y -qq --only-upgrade -o Dpkg::Options::=--force-confold $pkgs || ok=false
fi
# written as the program's own user, never as root. Why: that user owns the folder, so the name may be a link to a system file.
# Example: someone who broke into the program points it at /etc/shadow; root overwrote that file and gave it to them
runuser -u fasolya -- sh -c 'printf "{\"at\":%s000,\"ok\":%s}\n" "$1" "$2" > "$3"' sh "$(date +%s)" "$ok" "$DATA/postgres-fixes-result.json"
exit 0
