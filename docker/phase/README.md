# Phase

Private secrets manager at **https://secrets.lab.gabrielro.com**.

- Official frontend/backend: `phasehq/*:v2.79.0`.
- Runtime Compose files: `/opt/homelab/docker/phase/`.
- Persistent data: `/srv/docker/phase/postgres/` and `/srv/docker/phase/redis/`.
- Deployment secrets: `/srv/docker/phase/secrets/` (root-only directory).
- NPM target: `http://phase-gateway:80` on the existing `proxy-net`.
- TLS: existing `*.lab.gabrielro.com` wildcard certificate.
- NPM Advanced configuration: [npm-advanced.conf](npm-advanced.conf).
- Homepage entry: **Phase** under **Services**.

For CLI usage, a Go example and working across machines, see
[CLI y sincronización entre máquinas](CLI.md).

## Architecture

```text
LAN / Tailscale -> private DNS -> NPM (HTTPS)
                                   |
                         proxy-net: phase-gateway
                                   |
                          Phase project network
                          /                \
                  frontend:3000        backend:8000
                                       /        \
                                  PostgreSQL   Redis
                                       \        /
                                         worker
```

The gateway sends `/service/*` to the backend with `/service/` stripped, and other
requests to the frontend. It preserves the external HTTPS scheme. No Phase
container publishes host ports. The project network allows outbound traffic,
but is not shared with unrelated application stacks.

The NPM allowlist trusts the existing LAN, Tailscale range, loopback and
`proxy-net` subnet. Docker hairpin/SNAT traffic can appear as the bridge gateway,
so this is **not** isolation from other containers running on the trusted host.
Recheck the allowlist if those network ranges change.

## Account and onboarding

The bootstrap account uses a unique generated password. On the Mac:

```sh
cat ~/.local/share/phase/credentials.json
```

Deployment keys are backed up separately in
`~/.local/share/phase/deployment-secrets.json`. Both files are confidential and
outside Git. The login password is not stored in the server's Compose files.

Password authentication is enabled. SSO and SMTP are not configured; without
SMTP, registration activates the account immediately. Email verification,
notifications and email delivery have not been configured.

On first login, create the organisation and save its recovery material in a
separate safe place. This interactive encryption/recovery setup is not replaced
by the deployment keys or the bootstrap login password.

## Recreate or restore the deployment

Preserve the deployment secrets exactly. **Do not regenerate them on restart or
restore.** Copy `compose.yml` and `nginx.conf` into the runtime directory.

Provision these files under `/srv/docker/phase/secrets/`:

- `database_password`, `secret_key`, `server_secret`, `redis_password`: independent
  random 32-byte hex values on a fresh install; original values on a restore.
- `redis_config`:

```conf
bind 0.0.0.0
protected-mode yes
requirepass <same-value-as-redis_password>
appendonly yes
maxmemory 64mb
maxmemory-policy noeviction
```

Keep the directory `0700` and the mounted files readable by the container users
(`0444` files inside that root-only directory in this deployment). Docker Compose
bind-backed secrets are not an encrypted secret store.

From `/opt/homelab/docker/phase/`, as an authorised administrator:

```sh
sudo docker compose config --quiet
sudo docker compose up -d
sudo docker compose ps --all
```

The one-shot migrations service must exit with code 0 before the backend and
worker start. PostgreSQL requires password authentication over the network;
Redis also requires its generated password.

Recreate the NPM host using the target and wildcard certificate above. Paste
`npm-advanced.conf` into its Advanced tab. Existing DNS wildcard handles the name.

## Health and resources

```sh
curl --fail https://secrets.lab.gabrielro.com/api/health
curl --fail https://secrets.lab.gabrielro.com/service/health/
```

Expected: `{"status":"alive"}` and backend version `v2.79.0`.

This is a small homelab deployment: one Gunicorn worker, one background worker,
limited PostgreSQL connections and per-container memory/log limits. The vendor's
minimum is 2 GB RAM; this shares docker01's 4 GB with other applications. Monitor
real usage and increase capacity before heavy use; limits are not a guarantee
against memory exhaustion.

## Backups and updates

Back up PostgreSQL, all deployment secret files, Compose/gateway configuration
and any organisation/account recovery material. Redis has persistent storage,
but it is not a substitute for the PostgreSQL backup.

Example database backup on docker01 (run with a restrictive umask):

```sh
umask 077
docker exec phase-postgres-1 pg_dump -U phase -d phase |
  gzip > phase-database.sql.gz
```

Use a shell with `pipefail` and check the backup command's exit status. Copy the
backup off-host, compare SHA256 checksums and periodically test a restore into a
separate instance. Do not overwrite the live database to test recovery.

Before upgrading, review the release notes and update frontend/backend together.
Dependency image tags track their maintained release lines; review and pull
updates deliberately. After pulling/recreating services, restart the gateway so
its upstream Docker names are refreshed:

```sh
sudo docker compose pull
sudo docker compose up -d
sudo docker compose restart gateway
```

Rollback after a database migration may require restoring the pre-update database
and matching deployment keys, not just downgrading the image.

Official references:
[Compose deployment](https://docs.phase.dev/self-hosting/docker-compose),
[configuration](https://docs.phase.dev/self-hosting/configuration/envars),
[releases](https://github.com/phasehq/console/releases).
