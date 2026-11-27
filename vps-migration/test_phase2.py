"""Validate the actual Compose model without a Docker daemon or privileges."""
import json
from pathlib import Path
import subprocess
import unittest


HERE = Path(__file__).parent


class Phase2Tests(unittest.TestCase):
    def test_kuma_is_pinned_private_and_independent_of_home_dns(self):
        result = subprocess.run(
            ["docker", "compose", "-f", str(HERE / "kuma-compose.yml"),
             "config", "--format", "json"],
            capture_output=True, text=True,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        config = json.loads(result.stdout)
        service = config["services"]["uptime-kuma"]
        self.assertEqual(
            service["image"],
            "louislam/uptime-kuma@sha256:"
            "3e24e96c89efff0e3a4b0698cbdd36c15ad3022371db57166e5588853002ee5c",
        )
        self.assertEqual(len(service["ports"]), 1)
        port = service["ports"][0]
        self.assertEqual(port["host_ip"], "100.105.51.119")
        self.assertEqual(port["published"], "3001")
        self.assertEqual(port["target"], 3001)
        self.assertEqual(service["dns"], ["1.1.1.1", "9.9.9.9"])
        self.assertEqual(service["logging"]["driver"], "local")
        self.assertEqual(service["logging"]["options"]["max-size"], "10m")
        self.assertEqual(service["logging"]["options"]["max-file"], "3")
        self.assertEqual(service["restart"], "unless-stopped")
        self.assertTrue(config["networks"]["proxy-net"]["external"])
        volume = service["volumes"][0]
        self.assertEqual(volume["source"], "/srv/docker/uptime-kuma/data")
        self.assertEqual(volume["target"], "/app/data")
        # Compose omits false booleans from its normalized JSON.
        self.assertFalse(volume["bind"].get("create_host_path", False))
        self.assertNotIn("privileged", service)

    def test_prepare_rejects_missing_or_invalid_action(self):
        for args in [(), ("--unknown",), ("--apply", "unexpected")]:
            with self.subTest(args=args):
                result = subprocess.run(
                    ["bash", str(HERE / "phase2-prepare.sh"), *args],
                    capture_output=True, text=True,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Usage:", result.stderr)

    def test_deploy_rejects_missing_or_invalid_action(self):
        for args in [(), ("--unknown",), ("--apply", "unexpected")]:
            with self.subTest(args=args):
                result = subprocess.run(
                    ["bash", str(HERE / "phase2-deploy.sh"), *args],
                    capture_output=True, text=True,
                )
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Usage:", result.stderr)


if __name__ == "__main__":
    unittest.main()
