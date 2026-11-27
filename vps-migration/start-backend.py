#!/usr/bin/env python3
"""Start one backend after its bind address exists; repair incomplete Docker networks."""
import json
import subprocess
import sys


BACKENDS = {
    "snapotter": {
        "container": "SnapOtter", "base": "compose.yml", "port": "1349",
        "networks": {"proxy-net", "snapotter_snapotter-internal"},
    },
    "jellyfin": {
        "container": "jellyfin", "base": "compose.yaml", "port": "8096",
        "networks": {"proxy-net"},
    },
}


def ip_ready(interfaces):
    return any(
        interface.get("ifname") == "ens18"
        and address.get("family") == "inet"
        and address.get("local") == "192.168.1.55"
        for interface in interfaces
        for address in interface.get("addr_info", [])
    )


def needs_recreate(project, container):
    spec = BACKENDS[project]
    network = container.get("NetworkSettings", {})
    bindings = network.get("Ports", {}).get(spec["port"] + "/tcp") or []
    published = any(
        entry.get("HostIp") == "192.168.1.55"
        and entry.get("HostPort") == spec["port"] for entry in bindings
    )
    return not (
        container.get("State", {}).get("Running")
        and published
        and spec["networks"].issubset(network.get("Networks", {}))
    )


def compose_command(project, recreate):
    spec = BACKENDS[project]
    directory = "/opt/homelab/docker/" + project
    return [
        "/usr/bin/docker", "compose", "-p", project,
        "-f", directory + "/" + spec["base"],
        "-f", directory + "/compose.vps.yml",
        "up", "-d", "--no-deps", "--no-build", "--pull", "never",
        *(["--force-recreate"] if recreate else []),
        "--wait", "--wait-timeout", "120", spec["container"],
    ]


def main(project):
    interfaces = json.loads(subprocess.check_output(
        ["/usr/bin/ip", "-j", "-4", "address", "show", "dev", "ens18"], text=True
    ))
    if not ip_ready(interfaces):
        print("Waiting for ens18 / 192.168.1.55; no container changes.", flush=True)
        return 75  # systemd retries after DHCP makes the address available.
    result = subprocess.run(
        ["/usr/bin/docker", "inspect", BACKENDS[project]["container"]],
        capture_output=True, text=True,
    )
    container = json.loads(result.stdout)[0] if result.returncode == 0 else {}
    recreate = needs_recreate(project, container)
    print(f"{project}: repairing network={recreate}; no pulls/builds/dependency restarts.",
          flush=True)
    subprocess.run(compose_command(project, recreate), check=True)
    return 0


if __name__ == "__main__":
    if len(sys.argv) != 2 or sys.argv[1] not in BACKENDS:
        sys.exit("Usage: python3 start-backend.py {snapotter|jellyfin}")
    sys.exit(main(sys.argv[1]))
