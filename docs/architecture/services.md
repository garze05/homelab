# Services

## Nginx Proxy Manager

- Role: reverse proxy, internal HTTPS termination, and Let's Encrypt certificate management.
- Network: `proxy-net`.
- Persistent state: `/srv/docker/nginx-proxy-manager/`.
- Management hostname: `npm.lab.gabrielro.com`.

## AdGuard Home

- Role: private DNS, DNS rewrites, and advertisement/tracker filtering.
- Network mode: `host`.
- Persistent state: `/srv/docker/adguardhome/`.

AdGuard Home is intentionally not the mandatory DNS resolver for all of `docker01`, avoiding circular dependencies during DNS failures.

## Uptime Kuma

- Role: service availability monitoring and Telegram notifications, outside the homelab.
- Host: VPS `rn-gw01`, not `docker01`.
- Persistent state on the VPS: `/srv/docker/uptime-kuma/`.
- Private URL: `http://100.105.51.119:3001` (Tailscale required).

Kuma uses independent public DNS for Internet/Telegram, explicit private host entries
for existing web monitors, and queries AdGuard directly for the DNS monitor.
The old docker01 container, deployed Compose and Homepage card were removed.
Its original data were retained but must not be restored as an active docker01 stack.

## Portainer

- Role: Docker administration UI.
- Hostname: `portainer.lab.gabrielro.com`.
- Docker socket access: `/var/run/docker.sock`.

Socket access grants significant control over the Docker daemon, so Portainer must remain a private administrative service.

## Homepage

- Role: homelab landing page and dashboard.
- Hostname: `home.lab.gabrielro.com`.
- Persistent configuration: `/srv/docker/homepage/config/`.

## Tailscale

Tailscale runs on `pve01` and provides subnet routing independently of Docker
on docker01. The docker01 Tailscale service was observed inactive.
