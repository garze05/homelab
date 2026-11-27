"""Regression tests for delayed DHCP and incomplete Docker port restoration."""
import importlib.util
import contextlib
import io
from pathlib import Path
import subprocess
import unittest
from unittest.mock import patch


HERE = Path(__file__).parent
HELPER = HERE / "start-backend.py"


def load_helper():
    spec = importlib.util.spec_from_file_location("start_backend", HELPER)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


class BackendStartupTests(unittest.TestCase):
    def test_requires_the_exact_ipv4_on_the_expected_interface(self):
        module = load_helper()
        for interface, address, expected in [
            ("ens18", "192.168.1.55", True),
            ("ens18", "192.168.1.56", False),
            ("docker0", "192.168.1.55", False),
        ]:
            with self.subTest(interface=interface, address=address):
                data = [{"ifname": interface,
                         "addr_info": [{"family": "inet", "local": address}]}]
                self.assertEqual(module.ip_ready(data), expected)
        self.assertFalse(module.ip_ready([]))

    def test_running_and_healthy_is_not_enough_without_active_ports(self):
        module = load_helper()
        broken = {
            "State": {"Running": True, "Health": {"Status": "healthy"}},
            "HostConfig": {"PortBindings": {
                "8096/tcp": [{"HostIp": "192.168.1.55", "HostPort": "8096"}],
            }},
            "NetworkSettings": {"Ports": {}, "Networks": {}},
        }
        self.assertTrue(module.needs_recreate("jellyfin", broken))
        broken["NetworkSettings"] = {"Ports": {"8096/tcp": None},
                                    "Networks": {"proxy-net": {}}}
        self.assertTrue(module.needs_recreate("jellyfin", broken))

    def test_missing_ip_returns_retry_status_without_touching_docker(self):
        module = load_helper()
        with patch.object(module.subprocess, "check_output", return_value="[]"), \
             patch.object(module.subprocess, "run",
                          side_effect=AssertionError("Docker must not run before DHCP")), \
             contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(module.main("jellyfin"), 75)

    def test_healthy_publication_does_not_force_recreate(self):
        module = load_helper()
        good = {
            "State": {"Running": True},
            "NetworkSettings": {
                "Ports": {"1349/tcp": [
                    {"HostIp": "192.168.1.55", "HostPort": "1349"}]},
                "Networks": {"proxy-net": {}, "snapotter_snapotter-internal": {}},
            },
        }
        self.assertFalse(module.needs_recreate("snapotter", good))
        del good["NetworkSettings"]["Networks"]["proxy-net"]
        self.assertTrue(module.needs_recreate("snapotter", good))

    def test_repair_command_preserves_overrides_and_does_not_pull_or_build(self):
        module = load_helper()
        for project in ("snapotter", "jellyfin"):
            repair = module.compose_command(project, recreate=True)
            normal = module.compose_command(project, recreate=False)
            self.assertIn("--force-recreate", repair)
            self.assertNotIn("--force-recreate", normal)
            self.assertEqual(repair[repair.index("--pull") + 1], "never")
            self.assertIn("--no-build", repair)
            self.assertIn("--no-deps", repair)
            self.assertIn("--wait", repair)
            self.assertIn(f"/opt/homelab/docker/{project}/compose.vps.yml", repair)
            self.assertEqual(repair[-1], "SnapOtter" if project == "snapotter" else "jellyfin")

    def test_unknown_project_is_rejected_before_any_system_command(self):
        result = subprocess.run(
            ["python3", "-B", str(HELPER), "other"],
            capture_output=True, text=True,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("Usage:", result.stderr)


if __name__ == "__main__":
    unittest.main()
