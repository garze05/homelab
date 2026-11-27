#!/usr/bin/env bash
# Deploy only the staged, validated data; never changes the source homelab.
set -euo pipefail
umask 077
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DEST=/srv/docker/uptime-kuma
STATE=/home/garze05/vps-migration-state
die() { echo "$*" >&2; exit 1; }

[[ $# == 1 && "$1" == --apply ]] || die "Usage: sudo bash phase2-deploy.sh --apply"
[[ $EUID == 0 ]] || die "Use sudo"
[[ "$(hostname -s)" == rn-gw01 ]] || die "Expected host rn-gw01"
[[ "$(tailscale ip -4)" == 100.105.51.119 ]] || die "Unexpected Tailscale IP"
[[ -f "$STATE/kuma-source-stopped" && ! -L "$STATE/kuma-source-stopped" ]] \
  || die "Source stop and transfer have not been confirmed"
[[ ! -L "$DEST" && ! -L "$STATE" ]] || die "Symlink destination refused"
[[ ! -e "$DEST/data" && ! -L "$DEST/data" &&
   ! -e "$DEST/data.incoming" && ! -L "$DEST/data.incoming" ]] \
  || die "Destination data already exist; do not overwrite or redeploy blindly"
cmp -s "$HERE/kuma-compose.yml" "$DEST/compose.yml" || die "Compose differs from reviewed version"
[[ -z "$(docker ps -aq --filter 'name=^/homelab-uptime-kuma$')" ]] \
  || die "Target container already exists"
apt-config dump | grep -Fx 'Unattended-Upgrade::Automatic-Reboot "false";' \
  || die "Automatic reboots must remain disabled"
docker compose -f "$DEST/compose.yml" config --quiet
counts="$(python3 "$HERE/check-kuma-data.py" "$STATE/kuma-data")"
python3 -c 'import json,sys; d=json.loads(sys.argv[1]); assert d == {"users":1,"monitors":8}, "Unexpected source counts"' "$counts"

# shellcheck source=ticketwatch-health.sh
source "$HERE/ticketwatch-health.sh"
check_ticketwatch || die "Ticketwatch baseline unhealthy; no changes applied"
trap 'ticketwatch_exit_check "$?"' EXIT
echo "Deploys existing Kuma state: $counts"
echo "Panel will bind only to Tailscale 100.105.51.119:3001."
echo "Does NOT restart Docker, change SSH, update packages or configure Telegram."
read -r -p "Type START KUMA to continue: " confirmation
[[ "$confirmation" == "START KUMA" ]] || die "Cancelled"

cp -a "$STATE/kuma-data" "$DEST/data.incoming"
diff -qr "$STATE/kuma-data" "$DEST/data.incoming"
python3 "$HERE/check-kuma-data.py" "$DEST/data.incoming"
chown -R root:root "$DEST/data.incoming"
chmod 0700 "$DEST/data.incoming"
mv -T "$DEST/data.incoming" "$DEST/data"
docker compose -f "$DEST/compose.yml" up -d --wait --wait-timeout 120
docker inspect --format '{{json .HostConfig.PortBindings}}' homelab-uptime-kuma |
  python3 -c 'import json,sys; d=json.load(sys.stdin); assert d == {"3001/tcp":[{"HostIp":"100.105.51.119","HostPort":"3001"}]}, "Unexpected port publication"; print("Private port binding OK")'
curl --fail --silent --show-error --max-time 10 -o /dev/null \
  -w 'Kuma HTTP %{http_code}\n' http://100.105.51.119:3001/
docker compose -f "$DEST/compose.yml" ps
echo "Kuma started. Open http://100.105.51.119:3001 over Tailscale."
echo "Use the existing login. Configure Telegram privately: Chat -1005832833525, Thread 9."
echo "Notifications are NOT configured or tested yet. Keep original docker01 data."
