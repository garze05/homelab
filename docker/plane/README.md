# Plane Community (prepared, not deployed)

Adapted from the [official v1.5.1 release](https://github.com/makeplane/plane/releases/tag/v1.5.1).
The proxy joins the existing private `proxy-net` as `plane-proxy:80`; no host
ports are published. DNS, Nginx Proxy Manager, TLS and access controls are not
created by this Compose. Do not expose Plane or its admin publicly by default.

Before deployment, verify capacity, backups, the reverse proxy and Plane's
current security/upgrade notes. This is a multi-container application; the
previously observed 16 GiB of free disk and SnapOtter's 6 GiB RAM ceiling
make concurrent peak usage a constraint. A running deployment has not been tested.
Per-service memory limits, log rotation and health checks have not been sized
or tested. They must be addressed before deployment; avoid inventing limits
without measuring startup and migration peaks.

Provide `PLANE_DB_PASSWORD`, `PLANE_MQ_PASSWORD`, `PLANE_S3_USER`,
`PLANE_S3_PASSWORD`, `PLANE_SECRET_KEY`, and `PLANE_LIVE_SECRET_KEY` through
an existing private secret mechanism, never Git. Database and MQ passwords
must be URL-safe because they are interpolated into connection URLs. Preserve
all keys and credentials with the backups; changing them is not an upgrade.

Validate without printing secrets: `docker compose -f compose.yml config --quiet`.
Back up PostgreSQL, uploads, RabbitMQ/Redis state, proxy state and credentials
off-host and test recovery before relying on this service. Do not start it until
the access design and resources have been verified.

Community's official [MCP documentation](https://developers.plane.so/dev-tools/mcp-server-self-host)
specifies local stdio with a personal access token; OAuth registration is not
included in Community. The MCP is not configured by this Compose.
