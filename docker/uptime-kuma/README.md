# Uptime Kuma moved to the VPS

Uptime Kuma is no longer deployed on `docker01` or linked from its Homepage.

- VPS: `rn-gw01`
- Private access: `http://100.105.51.119:3001` (Tailscale required)
- Current Compose: [`../../vps-migration/kuma-compose.yml`](../../vps-migration/kuma-compose.yml)

The old container and its deployed Compose were removed. Original data under
`/srv/docker/uptime-kuma/data` on `docker01` were retained as a small recovery copy;
do not recreate the old instance as part of normal docker01 recovery.
