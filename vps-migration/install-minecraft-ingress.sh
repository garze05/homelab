#!/usr/bin/env bash
# VPS only; does not recreate NPM or restart Docker/Ticketwatch.
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
die() { echo "$*" >&2; exit 1; }
[[ $# == 1 && "$1" == --apply ]] || die "Usage: sudo bash install-minecraft-ingress.sh --apply"
[[ $EUID == 0 ]] || die "Use sudo"
[[ "$(hostname -s)" == rn-gw01 ]] || die "Expected VPS rn-gw01"
[[ -x /usr/lib/systemd/systemd-socket-proxyd ]] || die "Missing systemd TCP proxy"
[[ "$(tailscale ip -4)" == 100.105.51.119 ]] || die "Unexpected Tailscale address"
ufw status | grep -Fxq 'Status: active' || die "Expected active UFW"
for unit in minecraft-public.socket minecraft-public.service; do
  target="/etc/systemd/system/$unit"
  [[ ! -L "$target" ]] || die "Symlink refused: $target"
  if [[ -e "$target" ]] && ! cmp -s "$HERE/$unit" "$target"; then
    die "Different unit exists: $unit; review manually"
  fi
done
if ! systemctl is-active --quiet minecraft-public.socket; then
  if ss -H -lnt | awk '{print $4}' | grep -Eq ':25565$'; then
    die "Port 25565 already used by another listener"
  fi
fi
systemd-analyze verify "$HERE/minecraft-public.socket" "$HERE/minecraft-public.service"
nc -z -w 5 192.168.1.105 25565 \
  || die "Backend unreachable: check Minecraft, route and Tailscale grant first"
source "$HERE/ticketwatch-health.sh"
check_ticketwatch || die "Ticketwatch unhealthy; no changes applied"
trap 'ticketwatch_exit_check "$?"' EXIT
echo "Publishes ONLY Minecraft TCP 204.152.222.15:25565 -> 192.168.1.105:25565."
echo "No panel, NPM, Docker, SSH, DNS or reboot-policy changes."
read -r -p "Type PUBLISH MINECRAFT to continue: " confirmation
[[ "$confirmation" == "PUBLISH MINECRAFT" ]] || die "Cancelled"
for unit in minecraft-public.socket minecraft-public.service; do
  install -m 0644 "$HERE/$unit" "/etc/systemd/system/$unit"
done
systemctl daemon-reload
ufw allow in proto tcp from any to 204.152.222.15 port 25565 comment 'Minecraft Java'
systemctl enable --now minecraft-public.socket
systemctl is-active minecraft-public.socket
systemctl is-enabled minecraft-public.socket
ss -lnt | grep '204.152.222.15:25565'
echo "Socket installed. Validate externally with a Minecraft client."
