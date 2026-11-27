#!/usr/bin/env bash
# Ephemeral container only; never mount production /var/log or /usr/lib.
set -euo pipefail
[[ $# == 1 ]] || { echo "Usage: bash test-syslog-logrotate.sh CONFIG" >&2; exit 1; }
cp "$1" /tmp/rsyslog-test.conf
chmod 0644 /tmp/rsyslog-test.conf
getent group adm >/dev/null || groupadd adm
id syslog >/dev/null 2>&1 || useradd --system --no-create-home --user-group syslog
# Replace only the process-reopen hook inside this disposable filesystem.
mkdir -p /usr/lib/rsyslog
printf '#!/bin/sh\nexit 0\n' > /usr/lib/rsyslog/rsyslog-rotate
chmod 0755 /usr/lib/rsyslog/rsyslog-rotate
for iteration in 1 2 3 4 5; do
  truncate -s 11534336 /var/log/syslog
  logrotate -s /tmp/rsyslog-test.state /tmp/rsyslog-test.conf
  [[ "$(stat -c %s /var/log/syslog)" == 0 ]]
done
[[ -f /var/log/syslog.1 && -f /var/log/syslog.4.gz ]]
[[ ! -e /var/log/syslog.5 && ! -e /var/log/syslog.5.gz ]]
[[ "$(stat -c %U:%G:%a /var/log/syslog)" == syslog:adm:640 ]]
echo "PASS: syslog rotates over 10 MiB, retains four archives, and preserves secure ownership/mode."
