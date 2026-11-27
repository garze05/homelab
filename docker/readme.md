# Adding a self-hosted application

Applications run on `docker01` (`192.168.1.55`), not on the Proxmox host.
Compose definitions live here and are deployed under `/opt/homelab/docker/`.
Persistent state and secrets belong under `/srv/docker/`, outside Git.

## 1. Check requirements and recovery

- Read the application's official deployment guide and supported image versions.
- Check `free -h`, `df -h /`, `docker stats --no-stream`, and `docker network ls`.
- Budget for startup/migrations as well as normal usage. Do not silently increase VM RAM.
- Back up any existing database and configuration before changing them.
- For shared services such as Nginx Proxy Manager (NPM), take a consistent database
  backup using SQLite's backup API; do not just copy a live SQLite database file.
- Keep a private off-host backup and verify its checksum. Configuration backups
  can contain passwords and private keys.

## 2. Add a separate Compose project

Create `docker/<app>/compose.yml`. Use a distinct project name, supported image
versions, restart policies, health checks, bounded logs, and appropriate memory
limits. Put databases in their own persistent volumes or `/srv/docker/<app>/`.

An application with one web service usually needs only:

```yaml
name: example
services:
  web:
    image: vendor/app:<reviewed-version>
    restart: unless-stopped
    volumes:
      - /srv/docker/example/data:/app/data
    networks:
      proxy-net:
        aliases:
          - example-web

networks:
  proxy-net:
    external: true
```

Replace the image, container port and data path using the vendor's instructions.
Do not publish a host port just to reach an application through NPM.
`expose` is optional documentation, not a security boundary.

For multi-container applications, create a separate project network and attach
only the web entry point to `proxy-net`. Keep databases, caches and workers off
the shared proxy network. A normal Docker bridge still allows outbound traffic;
`internal: true` also restricts egress and must be chosen deliberately.

Avoid privileged containers and Docker socket mounts unless truly required.

## 3. Keep secrets outside Git

- Prefer Compose secrets and the application's `_FILE` variables when supported.
- Restrict the host secret directory to its owner (`0700`). Files must also be
  readable by the container's actual user when bind-mounted; `0600` host files
  are not automatically readable by a non-root container.
- Do not put actual passwords in Compose, examples, commits, URLs or logs.
- Do not print `docker compose config` or `docker inspect` environments when they
  may contain expanded secrets. Use `docker compose config --quiet`.
- Generate unique portal passwords. Save bootstrap credentials in a private
  location on the Mac, not inside the application they unlock.
- Back up encryption keys and database passwords along with the database.

## 4. Deploy without changing other applications

Copy only the new application's reviewed files to `/opt/homelab/docker/<app>/`.
Create its data and secret directories with appropriate ownership.

On `docker01`, from that directory:

```sh
sudo docker compose config --quiet
sudo docker compose pull
sudo docker compose up -d
sudo docker compose ps --all
```

Confirm database migrations completed and health checks pass before adding the
reverse-proxy route. Never use `docker compose down -v` as a troubleshooting step:
it can destroy persistent data.

## 5. Configure private DNS and HTTPS

AdGuard Home already rewrites `*.lab.gabrielro.com` to `192.168.1.55`.
Only add a specific rewrite when the application is hosted elsewhere.
Clients outside the LAN need the existing Tailscale routing and split DNS.

```sh
dig @192.168.1.55 example.lab.gabrielro.com A
```

In NPM, add a **Proxy Host**:

| Field | Value |
| --- | --- |
| Domain | `example.lab.gabrielro.com` |
| Forward hostname | Unique Docker network alias, e.g. `example-web` |
| Forward port | Application's container port, not a new host port |
| Scheme | HTTP inside Docker unless the application requires HTTPS |
| Certificate | Existing `*.lab.gabrielro.com` wildcard |
| Force SSL | Enabled |
| Websockets | Enable if required by the application |

Set the application's canonical URL to its **HTTPS** domain and configure trusted
proxy headers, allowed hosts, cookies and callback URLs as required by the vendor.
An application may need its own gateway to route frontend and API traffic.

Private DNS is not an access control. Use firewall rules or a suitable NPM source
allowlist for sensitive portals. Do not add public DNS, router forwarding or a
public tunnel merely to make a private application work.

Use NPM's UI or authenticated API, not edits to its generated proxy files or
direct database changes. Reuse the existing certificate; creating each app does
not require new DNS-provider API credentials.

## 6. Add the application to Homepage

The live file is `/srv/docker/homepage/config/services.yaml`.
Back it up, then add one entry under the existing `Services` group:

```yaml
    - Example:
        href: https://example.lab.gabrielro.com
        description: Short description
        icon: mdi-apps
        siteMonitor: https://example.lab.gabrielro.com/health
```

Use a real health endpoint, or the login page if none exists. Homepage usually
reloads configuration automatically; restart only its container if needed.
A link and monitor do not require an API widget or extra application credentials.

## 7. Verify and document

- Test the public-facing URL with normal certificate verification: no `curl -k`.
- Verify login, API routing, proxy headers and persistence after recreating the app.
- Check that only the intended web service joins `proxy-net`, and no database or
  unnecessary host port is exposed.
- Verify Homepage can reach the health endpoint from its own container.
- Recheck existing Docker health checks and RAM/swap after startup.
- Record deployment paths, pinned application version, backup/recovery steps,
  remaining onboarding and any untested access paths.
- Do not claim remote Tailscale access or disaster recovery was tested unless it was.

For updates, back up first and follow the app's migration instructions. When an
internal gateway resolves upstream names only at startup, restart it after
recreating its upstream services.

## Worked example: Phase

See [phase/README.md](phase/README.md). Its gateway joins `proxy-net` as
`phase-gateway:80`; the frontend, backend, worker, database and Redis stay on the
project network. NPM handles HTTPS for `secrets.lab.gabrielro.com`.
