#!/usr/bin/env bash
# Destination preparation only. Does not stop, copy or start Uptime Kuma.
set -euo pipefail
umask 022
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
DEST=/srv/docker/uptime-kuma
STAGING=/home/garze05/vps-migration-state
die() { echo "$*" >&2; exit 1; }

[[ $# == 1 && "$1" == --apply ]] || die "Usage: sudo bash phase2-prepare.sh --apply"
[[ $EUID == 0 ]] || die "Use sudo"
[[ "$(hostname -s)" == rn-gw01 ]] || die "Expected host rn-gw01"
[[ "$(tailscale ip -4)" == 100.105.51.119 ]] || die "Expected VPS Tailscale IP"
apt-config dump | grep -Fx 'Unattended-Upgrade::Automatic-Reboot "false";' \
  || die "Automatic reboots must remain disabled"
[[ "$(docker info --format '{{.LoggingDriver}}')" == local ]] || die "Expected local log driver"
[[ ! -e "$DEST/data" && ! -L "$DEST/data" ]] || die "Existing target data; review manually"
[[ ! -L "$DEST" && ! -L "$DEST/compose.yml" && ! -L "$STAGING" ]] || die "Symlink destination refused"
if [[ -e "$DEST/compose.yml" ]] && ! cmp -s "$HERE/kuma-compose.yml" "$DEST/compose.yml"; then
  die "Conflicting destination Compose; nothing overwritten"
fi
[[ -z "$(docker ps -aq --filter 'name=^/homelab-uptime-kuma$')" ]] \
  || die "Target container already exists"
docker compose -f "$HERE/kuma-compose.yml" config --quiet

# shellcheck source=ticketwatch-health.sh
source "$HERE/ticketwatch-health.sh"
check_ticketwatch || die "Ticketwatch baseline unhealthy; no changes applied"
trap 'ticketwatch_exit_check "$?"' EXIT
echo "Downloads pinned Kuma 2.5.3 and prepares its destination."
echo "Does NOT update packages, restart Docker, change firewall, migrate data or start Kuma."
read -r -p "Type PREPARE KUMA to continue: " confirmation
[[ "$confirmation" == "PREPARE KUMA" ]] || die "Cancelled"

IMAGE="$(docker compose -f "$HERE/kuma-compose.yml" config --images)"
docker pull "$IMAGE"
# Run only Node, with no network or data mount, to verify the image version.
[[ "$(docker run --rm --network none --entrypoint node "$IMAGE" \
  -p 'require("/app/package.json").version')" == 2.5.3 ]] || die "Unexpected Kuma version"
check_ticketwatch

if docker network inspect proxy-net >/dev/null 2>&1; then
  [[ "$(docker network inspect proxy-net --format '{{.Driver}}')" == bridge ]] \
    || die "Existing proxy-net is not a bridge network"
else
  docker network create --driver bridge proxy-net
fi
install -d -m 0755 "$DEST"
install -m 0644 "$HERE/kuma-compose.yml" "$DEST/compose.yml"
install -d -m 0700 -o garze05 -g garze05 "$STAGING"

docker compose -f "$DEST/compose.yml" config --quiet
echo "Destination prepared. Kuma has NOT been started; original data are unchanged."
echo "Next: stage data from docker01 after a clean stop, then deploy separately."
