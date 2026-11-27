#!/usr/bin/env bash
# Install on docker01, not the VPS. Does not reboot or restart Docker.
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
HELPER=/usr/local/libexec/homelab-start-backend.py
UNIT=/etc/systemd/system/homelab-backend@.service
die() { echo "$*" >&2; exit 1; }
[[ $# == 1 && "$1" == --apply ]] || die "Usage: sudo bash install-backend-startup.sh --apply"
[[ $EUID == 0 ]] || die "Use sudo"
[[ "$(hostname -s)" == docker01 ]] || die "Expected host docker01; do not run on the VPS"
for file in "$HELPER" "$UNIT"; do
  [[ ! -L "$file" ]] || die "Symlink destination refused: $file"
done
if [[ -e "$HELPER" ]] && ! cmp -s "$HERE/start-backend.py" "$HELPER"; then
  die "Different startup helper exists; review manually"
fi
if [[ -e "$UNIT" ]] && ! cmp -s "$HERE/homelab-backend@.service" "$UNIT"; then
  die "Different systemd unit exists; review manually"
fi
docker compose -p snapotter -f /opt/homelab/docker/snapotter/compose.yml \
  -f /opt/homelab/docker/snapotter/compose.vps.yml config --quiet
docker compose -p jellyfin -f /opt/homelab/docker/jellyfin/compose.yaml \
  -f /opt/homelab/docker/jellyfin/compose.vps.yml config --quiet
systemd-analyze verify "$HERE/homelab-backend@.service"
echo "Enables independent startup/recovery of SnapOtter and Jellyfin after DHCP."
echo "Healthy networks are left intact. Broken networks cause only that app to be recreated."
echo "Does NOT reboot, restart Docker, download images, or remove volumes."
read -r -p "Type ENABLE BACKEND RECOVERY to continue: " confirmation
[[ "$confirmation" == "ENABLE BACKEND RECOVERY" ]] || die "Cancelled"
install -d -m 0755 /usr/local/libexec
install -m 0644 "$HERE/start-backend.py" "$HELPER"
install -m 0644 "$HERE/homelab-backend@.service" "$UNIT"
systemctl daemon-reload
systemctl enable --now homelab-backend@snapotter.service homelab-backend@jellyfin.service
systemctl is-active homelab-backend@snapotter.service homelab-backend@jellyfin.service
systemctl is-enabled homelab-backend@snapotter.service homelab-backend@jellyfin.service
docker inspect --format '{{.Name}} {{.State.Status}} {{if .State.Health}}{{.State.Health.Status}}{{end}} {{json .NetworkSettings.Ports}}' SnapOtter jellyfin
echo "Startup recovery installed. A real VM reboot has NOT been tested."
