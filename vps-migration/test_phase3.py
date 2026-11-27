"""Compile the public ingress and backend override without starting containers."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


HERE = Path(__file__).parent


def compose_json(path):
    result = subprocess.run(
        ["docker", "compose", "-f", str(path), "config", "--format", "json"],
        capture_output=True, text=True,
    )
    if result.returncode:
        raise AssertionError(result.stderr)
    return json.loads(result.stdout)


class Phase3Tests(unittest.TestCase):
    def test_public_ports_and_private_admin_are_explicitly_bound(self):
        config = compose_json(HERE / "public-nginx-compose.yml")
        service = config["services"]["nginx-proxy-manager"]
        ports = {(p["host_ip"], p["published"], p["target"]) for p in service["ports"]}
        self.assertEqual(ports, {
            ("204.152.222.15", "80", 80),
            ("204.152.222.15", "443", 443),
            ("100.105.51.119", "81", 81),
        })
        self.assertEqual(service["image"],
                         "jc21/nginx-proxy-manager@sha256:"
                         "52b2c59994f3d36acfcf70a1626f29734df0ed8c71bacc0269f78b6f939858bb")
        self.assertEqual(service["logging"]["driver"], "local")
        self.assertEqual(service["logging"]["options"], {"max-size": "10m", "max-file": "3"})
        self.assertEqual(service["dns"], ["1.1.1.1", "9.9.9.9"])
        self.assertEqual(set(service["networks"]), {"public-ingress"})
        self.assertEqual(config["networks"]["public-ingress"]["driver"], "bridge")
        volumes = {v["target"]: v for v in service["volumes"]}
        self.assertEqual(volumes["/data"]["source"], "/srv/docker/public-nginx/data")
        self.assertEqual(volumes["/etc/letsencrypt"]["source"],
                         "/srv/docker/public-nginx/letsencrypt")
        rotation = volumes["/etc/homelab-public-logrotate.conf"]
        self.assertTrue(rotation["read_only"])
        for volume in volumes.values():
            self.assertFalse(volume.get("bind", {}).get("create_host_path", False))
        self.assertNotIn("/var/run/docker.sock", volumes)

    def test_snapotter_override_changes_only_one_private_port(self):
        # A minimal original isolates what this override can change.
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory) / "compose.yml"
            base.write_text("name: snapotter\nservices:\n  SnapOtter:\n"
                            "    image: snapotter/snapotter:latest\n"
                            "    environment:\n      AUTH_ENABLED: 'true'\n")
            result = subprocess.run(
                ["docker", "compose", "-f", str(base), "-f",
                 str(HERE / "snapotter-vps.override.yml"), "config", "--format", "json"],
                capture_output=True, text=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            config = json.loads(result.stdout)
            self.assertEqual(set(config["services"]), {"SnapOtter"})
            service = config["services"]["SnapOtter"]
            self.assertEqual(service["environment"]["AUTH_ENABLED"], "true")
            self.assertEqual(service["image"], "snapotter/snapotter:latest")
            self.assertEqual(len(service["ports"]), 1)
            port = service["ports"][0]
            self.assertEqual((port["host_ip"], port["published"], port["target"]),
                             ("192.168.1.55", "1349", 1349))

    def test_public_setup_rejects_missing_or_unknown_action(self):
        for args in [(), ("--unknown",), ("--apply", "unexpected")]:
            with self.subTest(args=args):
                result = subprocess.run(
                    ["bash", str(HERE / "phase3-public-nginx.sh"), *args],
                    capture_output=True, text=True,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Usage:", result.stderr)

    def test_jellyfin_limits_http_but_preserves_discovery(self):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory) / "compose.yml"
            base.write_text("name: jellyfin\nservices:\n  jellyfin:\n"
                            "    image: jellyfin/jellyfin\n")
            result = subprocess.run(
                ["docker", "compose", "-f", str(base), "-f",
                 str(HERE / "jellyfin-vps.override.yml"), "config", "--format", "json"],
                capture_output=True, text=True,
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            service = json.loads(result.stdout)["services"]["jellyfin"]
            ports = {(p.get("host_ip", ""), p["published"], p["target"], p["protocol"])
                     for p in service["ports"]}
            self.assertEqual(ports, {
                ("192.168.1.55", "8096", 8096, "tcp"),
                ("", "7359", 7359, "udp"),
            })


if __name__ == "__main__":
    unittest.main()
