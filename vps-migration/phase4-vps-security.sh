#!/usr/bin/env bash
# Run interactively on rn-gw01, keeping the original SSH session open.
set -euo pipefail
umask 077
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SSH_TARGET=/etc/ssh/sshd_config.d/00-homelab-hardening.conf
ROTATE_TARGET=/etc/logrotate.d/rsyslog
ROLLBACK=homelab-ssh-rollback
UNITS=(homelab-rsyslog-logrotate.service homelab-rsyslog-logrotate.timer)
die() { echo "$*" >&2; exit 1; }
[[ $# == 1 && "$1" == --apply ]] || die "Usage: sudo bash phase4-vps-security.sh --apply"
[[ $EUID == 0 ]] || die "Use sudo"
[[ "$(hostname -s)" == rn-gw01 ]] || die "Expected VPS rn-gw01, not docker01"
[[ ! -e "$SSH_TARGET" && ! -L "$SSH_TARGET" ]] || die "SSH policy already exists; review before repeating"
[[ ! -L "$ROTATE_TARGET" ]] || die "Symlink rsyslog policy refused"
[[ "$(sha256sum "$ROTATE_TARGET" | awk '{print $1}')" == \
  1e493ae5151c429d214d2f43e69da4431e6293abf755a7b3d367f7180f3f005e ]] \
  || die "Rsyslog policy differs from audited baseline; review manually"
for unit in "${UNITS[@]}"; do
  [[ ! -e "/etc/systemd/system/$unit" && ! -L "/etc/systemd/system/$unit" ]] \
    || die "Existing unit $unit; review manually"
done
if systemctl is-active --quiet "$ROLLBACK.timer"; then
  die "A pending SSH rollback already exists; review first"
fi
[[ -s /home/garze05/.ssh/authorized_keys ]] || die "No standard authorized_keys found"
ssh-keygen -l -f /home/garze05/.ssh/authorized_keys >/dev/null
/usr/sbin/sshd -t
id syslog >/dev/null
getent group adm >/dev/null
systemd-analyze verify "${UNITS[@]/#/$HERE/}"

# shellcheck source=ticketwatch-health.sh
source "$HERE/ticketwatch-health.sh"
check_ticketwatch || die "Ticketwatch unhealthy; no changes applied"
WORK="$(mktemp -d /run/homelab-security.XXXXXX)"
changed=false
committed=false
timer=false
cleanup() {
  local code=$?
  trap - EXIT HUP INT TERM
  if [[ "$changed" == true && "$committed" == false ]]; then
    echo "SSH was not confirmed; reverting only this script's policy." >&2
    bash "$WORK/rollback.sh" || code=1
  fi
  if [[ "$timer" == true ]]; then
    systemctl stop "$ROLLBACK.timer" "$ROLLBACK.service" 2>/dev/null || true
  fi
  rm -f "$WORK/hardening.conf" "$WORK/sshd-test.conf" "$WORK/rsyslog" "$WORK/rollback.sh"
  rmdir "$WORK"
  if ! check_ticketwatch; then code=1; fi
  exit "$code"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

install -m 0644 "$HERE/config/etc/ssh/sshd_config.d/00-homelab-hardening.conf" "$WORK/hardening.conf"
install -m 0644 "$HERE/config/etc/logrotate.d/rsyslog" "$WORK/rsyslog"
printf 'Include "%s"\nInclude /etc/ssh/sshd_config\n' "$WORK/hardening.conf" > "$WORK/sshd-test.conf"
verify_policy() {
  local config="$1" user output expected
  for user in garze05 root; do
    output="$(/usr/sbin/sshd -T -f "$config" -C "user=$user,host=client,addr=198.51.100.2,laddr=204.152.222.15,lport=22")"
    for expected in "permitrootlogin no" "passwordauthentication no" \
      "kbdinteractiveauthentication no" "pubkeyauthentication yes" \
      "authenticationmethods publickey" "permitemptypasswords no" \
      "allowtcpforwarding yes"; do
      grep -Fxq "$expected" <<< "$output" || die "Effective SSH policy differs: $expected"
    done
  done
}
/usr/sbin/sshd -t -f "$WORK/sshd-test.conf"
verify_policy "$WORK/sshd-test.conf"
/usr/sbin/logrotate --debug "$WORK/rsyslog"
echo "Keep this SSH connection open. Verify provider console access before continuing."
echo "Have a NEW connection authenticated with a key, not a password."
echo "Will disable root/password SSH; sudo and SSH tunnels remain available."
echo "No package updates, Docker restarts, VM/VPS reboots or Tailscale/DNS changes."
read -r -p "Type KEY AND CONSOLE VERIFIED to continue: " confirmation
[[ "$confirmation" == "KEY AND CONSOLE VERIFIED" ]] || die "Cancelled"

HASH="$(sha256sum "$WORK/hardening.conf" | awk '{print $1}')"
cat > "$WORK/rollback.sh" <<EOF
#!/usr/bin/env bash
set -euo pipefail
if [[ -f "$SSH_TARGET" && ! -L "$SSH_TARGET" ]] &&
   [[ "\$(sha256sum "$SSH_TARGET" | awk '{print \$1}')" == "$HASH" ]]; then
  rm -- "$SSH_TARGET"
  /usr/sbin/sshd -t
  systemctl reload ssh.service
fi
EOF
chmod 0700 "$WORK/rollback.sh"
bash -n "$WORK/rollback.sh"
systemd-run --quiet --collect --unit="$ROLLBACK" --on-active=5min \
  /usr/bin/bash "$WORK/rollback.sh"
timer=true
install -m 0644 "$WORK/hardening.conf" "$SSH_TARGET"
changed=true
/usr/sbin/sshd -t
verify_policy /etc/ssh/sshd_config
systemctl reload ssh.service

echo "SSH reloaded. Open a SECOND terminal and run:"
echo "ssh -o ControlMaster=no -o ControlPath=none -o PasswordAuthentication=no -o KbdInteractiveAuthentication=no garze05@204.152.222.15"
echo "Automatic rollback in 5 minutes unless you confirm below."
read -r -p "Only after the NEW connection succeeds, type NEW KEY CONNECTION OK: " confirmation
[[ "$confirmation" == "NEW KEY CONNECTION OK" ]] || die "SSH not confirmed"
systemctl stop "$ROLLBACK.timer"
# --collect may already have unloaded the inactive service after stopping its timer.
systemctl stop "$ROLLBACK.service" 2>/dev/null || true
timer=false
[[ -f "$SSH_TARGET" ]] || die "Policy was already rolled back; review before retrying"
verify_policy /etc/ssh/sshd_config
committed=true

# SSH is now committed. A later log-rotation failure does not undo verified SSH.
install -m 0644 "$WORK/rsyslog" "$ROTATE_TARGET"
for unit in "${UNITS[@]}"; do
  install -m 0644 "$HERE/$unit" "/etc/systemd/system/$unit"
done
systemctl daemon-reload
systemctl enable --now homelab-rsyslog-logrotate.timer
systemctl start homelab-rsyslog-logrotate.service
systemctl is-active ssh.service fail2ban.service homelab-rsyslog-logrotate.timer
systemctl show homelab-rsyslog-logrotate.service -p Result -p ExecMainStatus
echo "Key-only SSH confirmed; direct root login disabled. Syslog size rotation enabled."
echo "Automatic reboot policy was NOT changed; Docker and Ticketwatch were not restarted."
