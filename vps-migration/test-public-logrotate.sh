#!/usr/bin/env bash
# Run only in an ephemeral NPM container, with no production volumes mounted.
set -euo pipefail
[[ $# == 1 ]] || { echo "Usage: bash test-public-logrotate.sh CONFIG" >&2; exit 1; }
cp "$1" /tmp/public-nginx-test.conf
chmod 0644 /tmp/public-nginx-test.conf
# The normal s6 startup creates these aliases for the image's default PUID/PGID 0.
# This isolated test bypasses s6, so reproduce only that prerequisite.
groupadd --non-unique --gid 0 npm
useradd --system --non-unique --uid 0 --gid 0 --no-create-home --shell /bin/false npm
mkdir -p /data/logs
chown npm:npm /data/logs
LOG=/data/logs/proxy-host-999_access.log
for iteration in 1 2 3 4; do
  truncate -s 11534336 "$LOG"
  chown npm:npm "$LOG"
  logrotate -s /tmp/public-nginx-test.state /tmp/public-nginx-test.conf
  [[ "$(stat -c %s "$LOG")" == 0 ]]
done
[[ -f "$LOG.1" && -f "$LOG.2.gz" && -f "$LOG.3.gz" ]]
[[ ! -e "$LOG.4" && ! -e "$LOG.4.gz" ]]
before="$(stat -c %i "$LOG.1")"
truncate -s 1024 "$LOG"
logrotate -s /tmp/public-nginx-test.state /tmp/public-nginx-test.conf
[[ "$(stat -c %s "$LOG")" == 1024 && "$(stat -c %i "$LOG.1")" == "$before" ]]
echo "PASS: rotation above 10 MiB, three archives, compression, and no repeated small-file rotation."
