# changedetection.io (prepared, not deployed)

The app joins the existing private `proxy-net` at `changedetection:5000`;
there are no published host ports and no browser service. This is sufficient
for ordinary HTTP checks; JavaScript-heavy sites may need a separately evaluated
browser service. DNS, Nginx Proxy Manager, TLS and authentication are not
created here. Restrict access and configure application authentication before use.

Validate with `docker compose config --quiet`. Back up the `changedetection-data`
volume off-host; it contains watch definitions and potentially sensitive snapshots.
Check resource and disk usage before adding watches. No deployment is implied.
The 512 MiB limit is an initial budget, not a tested guarantee. No application
health check has been verified yet. The pinned image tag must be verified on the
target architecture before deployment; upgrade deliberately after a backup.
