#!/usr/bin/env bash
# Run only after reviewing README.md. No application deployment or SSH changes.
set -euo pipefail
umask 022

HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
ENABLE_AUTO_REBOOT=false
FILES=(
  etc/docker/daemon.json
  etc/apt/apt.conf.d/99-vps-security
  etc/systemd/journald.conf.d/90-vps-limits.conf
  etc/fail2ban/jail.d/90-vps-sshd.local
)

die() { echo "$*" >&2; exit 1; }
usage() { die "Usage: bash phase1.sh --render DIRECTORY [--enable-auto-reboot] | --apply | --enable-auto-reboot"; }

config_content() {
  if [[ "$1" == etc/apt/apt.conf.d/99-vps-security && "$ENABLE_AUTO_REBOOT" == true ]]; then
    sed 's/Automatic-Reboot "false"/Automatic-Reboot "true"/' "$HERE/config/$1"
  else
    cat "$HERE/config/$1"
  fi
}

write_config() {
  local file="$1" target="$2" temporary
  mkdir -p "$(dirname "$target")"
  temporary="$(mktemp "$target.XXXXXX")"
  if ! config_content "$file" > "$temporary"; then
    rm -f "$temporary"
    return 1
  fi
  chmod 0644 "$temporary"
  mv -f "$temporary" "$target"
}

check_configs() {
  local root="$1" file target
  # Check every destination before writing any managed configuration.
  for file in "${FILES[@]}"; do
    target="$root/$file"
    [[ ! -L "$target" ]] || die "Symlink destination refused: $target"
    if [[ -e "$target" ]] && ! cmp -s <(config_content "$file") "$target"; then
      die "Conflicting configuration: $target (review manually; nothing overwritten)"
    fi
  done
}

render() {
  local root="$1" file
  [[ -d "$root" ]] || die "Destination directory must already exist: $root"
  check_configs "$root"
  for file in "${FILES[@]}"; do
    write_config "$file" "$root/$file"
  done
}

case "${1:-}" in
  --render)
    [[ $# == 2 || ( $# == 3 && "$3" == --enable-auto-reboot ) ]] || usage
    [[ -n "$2" && "$2" != / ]] || usage
    [[ $# == 2 ]] || ENABLE_AUTO_REBOOT=true
    [[ $EUID != 0 ]] || die "Render as an unprivileged user, not root."
    render "$2"
    echo "Rendered configuration only; no services changed."
    exit 0
    ;;
  --apply) [[ $# == 1 ]] || usage ;;
  --enable-auto-reboot)
    [[ $# == 1 ]] || usage
    ENABLE_AUTO_REBOOT=true
    ;;
  *) usage ;;
esac

[[ $EUID == 0 ]] || die "Use sudo bash phase1.sh $1"
[[ "$(hostname -s)" == rn-gw01 ]] || die "Expected host rn-gw01"
# shellcheck source=/dev/null
source /etc/os-release
[[ "$ID" == ubuntu && "$VERSION_ID" == 24.04 ]] || die "Expected Ubuntu 24.04"
[[ "$(timedatectl show -p Timezone --value)" == Etc/UTC ]] || die "Expected Etc/UTC timezone"
[[ "$(dpkg --print-architecture)" == amd64 ]] || die "Expected amd64"

if [[ "$ENABLE_AUTO_REBOOT" == true ]]; then
  policy=etc/apt/apt.conf.d/99-vps-security
  [[ -f "/$policy" && ! -L "/$policy" ]] || die "Apply phase 1 first; no managed reboot policy found"
  if ! cmp -s "$HERE/config/$policy" "/$policy" &&
     ! cmp -s <(config_content "$policy") "/$policy"; then
    die "Conflicting configuration: /$policy"
  fi
  echo "Enables necessary automatic reboots at 08:00 UTC, including with users logged in."
  echo "This will end Chrome sessions at a future reboot. It does not reboot now."
  read -r -p "Type ENABLE REBOOTS rn-gw01 to continue: " confirmation
  [[ "$confirmation" == "ENABLE REBOOTS rn-gw01" ]] || die "Cancelled"
  write_config "$policy" "/$policy"
  apt-config dump | grep -E 'Unattended-Upgrade::Automatic-Reboot'
  exit 0
fi

[[ "$(sshd -T | awk '$1 == "port" {print $2}')" == 22 ]] || die "Expected SSH port 22"
check_configs ""
[[ ! -e /etc/apt/sources.list.d/docker.list &&
   ! -e /etc/apt/sources.list.d/docker.sources ]] || die "Existing Docker repository; review manually"
if command -v docker >/dev/null; then
  [[ -z "$(docker ps -aq)" ]] || die "Existing containers; review Docker/firewall before applying"
fi
[[ "$(ufw status)" == "Status: inactive" ]] || die "Existing active UFW policy; review manually"
grep -Eq '^IPV6=yes$' /etc/default/ufw || die "Enable UFW IPv6 support before applying"

echo "Keep this SSH session open and have the provider console available."
echo "Updates/installs packages; configures firewall/log limits; DISABLES automatic reboots."
echo "Does NOT change SSH settings, authenticate Tailscale, migrate apps or reboot now."
read -r -p "Type PREPARE rn-gw01 to continue: " confirmation
[[ "$confirmation" == "PREPARE rn-gw01" ]] || die "Cancelled"

# shellcheck source=ticketwatch-health.sh
source "$HERE/ticketwatch-health.sh"
check_ticketwatch || die "Ticketwatch baseline unhealthy; no changes applied"
trap 'ticketwatch_exit_check "$?"' EXIT

# Install log limits before Docker starts for the first time, and explicitly
# disable automatic reboots before updating any packages.
render /
apt-config dump | grep -Fx 'Unattended-Upgrade::Automatic-Reboot "false";' \
  || die "Automatic reboot is not effectively disabled; review APT configuration"
export DEBIAN_FRONTEND=noninteractive
# List restart recommendations; don't let needrestart restart user sessions.
# Package maintainer scripts may still restart services: health checks are required.
export NEEDRESTART_MODE=l
apt-get update
apt-get -o Dpkg::Options::=--force-confold upgrade -y
check_ticketwatch
apt-get install -y ca-certificates curl ufw fail2ban unattended-upgrades \
  docker.io docker-compose-v2
check_ticketwatch

# Official signed Tailscale repository, without executing a downloaded script.
curl --fail --show-error --silent --location \
  https://pkgs.tailscale.com/stable/ubuntu/noble.noarmor.gpg \
  -o /usr/share/keyrings/tailscale-archive-keyring.gpg
curl --fail --show-error --silent --location \
  https://pkgs.tailscale.com/stable/ubuntu/noble.tailscale-keyring.list \
  -o /etc/apt/sources.list.d/tailscale.list
chmod 0644 /usr/share/keyrings/tailscale-archive-keyring.gpg \
  /etc/apt/sources.list.d/tailscale.list
apt-get update
apt-get install -y tailscale
check_ticketwatch

dockerd --validate --config-file=/etc/docker/daemon.json
fail2ban-client -t

# Docker must remain empty in phase 1: UFW alone does not protect published ports.
ufw default deny incoming
ufw default allow outgoing
ufw allow 22/tcp comment 'SSH recovery during migration'
ufw allow 80/tcp comment 'Public HTTP ingress'
ufw allow 443/tcp comment 'Public HTTPS ingress'
ufw allow in on tailscale0 to any port 81 proto tcp comment 'Private NPM admin'
ufw allow in on tailscale0 to any port 3001 proto tcp comment 'Private Kuma admin'
ufw --force enable

systemctl enable --now docker tailscaled fail2ban apt-daily.timer apt-daily-upgrade.timer
systemctl restart docker fail2ban systemd-journald

echo "=== Phase 1 checks ==="
systemctl is-active docker tailscaled fail2ban
docker info --format 'Docker logging driver: {{.LoggingDriver}}'
docker compose version
ufw status verbose
fail2ban-client status sshd
apt-config dump | grep -E 'APT::Periodic|Unattended-Upgrade::Automatic-Reboot'
systemd-analyze cat-config systemd/journald.conf
systemctl list-timers apt-daily.timer apt-daily-upgrade.timer --no-pager
echo "Phase 1 applied. Test a SECOND SSH connection before closing this one."
echo "Tailscale is not authenticated. No containers or applications deployed."
echo "Pending reboot was not performed. Review README.md before the next phase."
echo "Automatic reboots remain DISABLED until --enable-auto-reboot is explicitly used."
