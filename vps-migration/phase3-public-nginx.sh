#!/usr/bin/env bash
# Fresh public proxy only: never imports private hosts, credentials or certificates.
set -euo pipefail
umask 022
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DEST=/srv/docker/public-nginx
UNITS=(homelab-public-nginx.service homelab-public-nginx-logrotate.service homelab-public-nginx-logrotate.timer)
die() { echo "$*" >&2; exit 1; }

[[ $# == 1 && "$1" == --apply ]] || die "Usage: sudo bash phase3-public-nginx.sh --apply"
[[ $EUID == 0 ]] || die "Use sudo"
[[ "$(hostname -s)" == rn-gw01 ]] || die "Expected host rn-gw01"
[[ "$(tailscale ip -4)" == 100.105.51.119 ]] || die "Unexpected Tailscale IP"
apt-config dump | grep -Fx 'Unattended-Upgrade::Automatic-Reboot "false";' \
  || die "Automatic reboots must remain disabled"
[[ ! -e "$DEST" && ! -L "$DEST" ]] || die "Destination exists; review manually, do not overwrite"
[[ -z "$(docker ps -aq --filter 'name=^/homelab-public-nginx$')" ]] \
  || die "Public proxy container already exists"
if ss -H -lnt | awk '{print $4}' | grep -Eq ':(80|81|443)$'; then
  die "An ingress/admin port is already in use"
fi
for unit in "${UNITS[@]}"; do
  [[ ! -e "/etc/systemd/system/$unit" && ! -L "/etc/systemd/system/$unit" ]] \
    || die "Existing unit $unit; review manually"
done
docker compose -f "$HERE/public-nginx-compose.yml" config --quiet
systemd-analyze verify "${UNITS[@]/#/$HERE/}"

# shellcheck source=ticketwatch-health.sh
source "$HERE/ticketwatch-health.sh"
check_ticketwatch || die "Ticketwatch baseline unhealthy; no changes applied"
trap 'ticketwatch_exit_check "$?"' EXIT
echo "Starts a NEW public proxy on 204.152.222.15:80/443; admin only on Tailscale :81."
echo "Does NOT copy private .lab hosts or change DNS, router, Proxmox, Kuma or local NGINX."
read -r -p "Type START PUBLIC NGINX to continue: " confirmation
[[ "$confirmation" == "START PUBLIC NGINX" ]] || die "Cancelled"

IMAGE="$(docker compose -f "$HERE/public-nginx-compose.yml" config --images)"
docker pull "$IMAGE"
check_ticketwatch
install -d -m 0755 "$DEST"
install -d -m 0700 "$DEST/data" "$DEST/letsencrypt"
install -m 0644 "$HERE/public-nginx-compose.yml" "$DEST/compose.yml"
install -m 0644 "$HERE/public-nginx-logrotate.conf" "$DEST/logrotate.conf"
for unit in "${UNITS[@]}"; do
  install -m 0644 "$HERE/$unit" "/etc/systemd/system/$unit"
done
systemctl daemon-reload
systemctl enable --now homelab-public-nginx.service
curl --fail --silent --show-error --retry 30 --retry-all-errors --retry-delay 2 \
  --max-time 5 -o /dev/null -w 'NPM API HTTP %{http_code}\n' \
  http://100.105.51.119:81/api/
docker exec homelab-public-nginx nginx -t
docker exec homelab-public-nginx logrotate --debug /etc/homelab-public-logrotate.conf
systemctl enable --now homelab-public-nginx-logrotate.timer
systemctl start homelab-public-nginx-logrotate.service
docker inspect --format '{{json .HostConfig.PortBindings}}' homelab-public-nginx |
  python3 -c 'import json,sys; d=json.load(sys.stdin); expected={"80/tcp":[{"HostIp":"204.152.222.15","HostPort":"80"}],"443/tcp":[{"HostIp":"204.152.222.15","HostPort":"443"}],"81/tcp":[{"HostIp":"100.105.51.119","HostPort":"81"}]}; assert d == expected, "Unexpected port bindings"; print("Public ingress and private admin bindings OK")'
systemctl is-active homelab-public-nginx.service homelab-public-nginx-logrotate.timer
docker compose -f "$DEST/compose.yml" ps
echo "Open http://100.105.51.119:81 over Tailscale and set up the NEW admin account."
echo "No application hosts or TLS certificates have been configured yet."
echo "Do not import the private .lab proxy hosts. Do not modify the apex DNS records."
