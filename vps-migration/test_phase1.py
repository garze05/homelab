"""Local, unprivileged tests. Never installs packages or changes this machine."""
import json
from pathlib import Path
import subprocess
import tempfile
import unittest


SCRIPT = Path(__file__).with_name("phase1.sh")


class Phase1Tests(unittest.TestCase):
    def run_script(self, *args):
        return subprocess.run(
            ["bash", str(SCRIPT), *map(str, args)], capture_output=True, text=True
        )

    def test_render_produces_bounded_logs_and_requested_reboot_policy(self):
        with tempfile.TemporaryDirectory() as directory:
            result = self.run_script("--render", directory)
            self.assertEqual(result.returncode, 0, result.stderr)
            root = Path(directory)
            docker = json.loads((root / "etc/docker/daemon.json").read_text())
            self.assertEqual(docker["log-driver"], "local")
            self.assertEqual(docker["log-opts"]["max-size"], "10m")
            self.assertEqual(docker["log-opts"]["max-file"], "3")
            self.assertNotIn("hosts", docker)
            apt = (root / "etc/apt/apt.conf.d/99-vps-security").read_text()
            self.assertIn('Automatic-Reboot-Time "08:00"', apt)
            self.assertIn('Automatic-Reboot "false"', apt)
            journal = (root / "etc/systemd/journald.conf.d/90-vps-limits.conf").read_text()
            self.assertIn("SystemMaxUse=100M", journal)
            jail = (root / "etc/fail2ban/jail.d/90-vps-sshd.local").read_text()
            self.assertIn("enabled = true", jail)
            self.assertIn("backend = systemd", jail)
            # Rendering twice must not damage existing configuration.
            self.assertEqual(self.run_script("--render", directory).returncode, 0)

    def test_auto_reboot_requires_explicit_opt_in(self):
        with tempfile.TemporaryDirectory() as directory:
            result = self.run_script("--render", directory, "--enable-auto-reboot")
            self.assertEqual(result.returncode, 0, result.stderr)
            apt = (Path(directory) / "etc/apt/apt.conf.d/99-vps-security").read_text()
            self.assertIn('Automatic-Reboot "true"', apt)
            self.assertIn('Automatic-Reboot-Time "08:00"', apt)

    def test_ticketwatch_requires_all_four_services_active(self):
        library = SCRIPT.with_name("ticketwatch-health.sh")
        healthy = "\n".join(
            f"ticketwatch-{service}@cuenta_damaris.service: active"
            for service in ("monitor", "vnc", "chrome", "xvfb")
        )
        cases = {
            healthy: 0,
            healthy.replace("chrome@cuenta_damaris.service: active",
                            "chrome@cuenta_damaris.service: inactive"): 1,
            healthy.replace("vnc@cuenta_damaris.service: active",
                            "vnc@cuenta_damaris.service: failed"): 1,
            "\n".join(healthy.splitlines()[:-1]): 1,
            healthy + "\n" + healthy.splitlines()[0]: 1,
            "": 1,
        }
        for output, expected in cases.items():
            with self.subTest(output=output):
                result = subprocess.run(
                    ["bash", "-c",
                     'source "$1"; ticketwatch_status_is_healthy "$(cat)"',
                     "bash", str(library)],
                    input=output, capture_output=True, text=True,
                )
                self.assertEqual(result.returncode, expected, result.stderr)

    def test_final_health_check_sets_failure_exit_and_preserves_install_errors(self):
        library = SCRIPT.with_name("ticketwatch-health.sh")
        healthy = "\n".join(
            f"ticketwatch-{service}@cuenta_damaris.service: active"
            for service in ("monitor", "vnc", "chrome", "xvfb")
        )
        for output, install_exit, expected in [
            (healthy, 0, 0),
            (healthy, 7, 7),
            (healthy.replace(": active", ": failed", 1), 0, 1),
            (healthy.replace(": active", ": failed", 1), 7, 7),
            ("", 0, 1),
        ]:
            with self.subTest(output=output, install_exit=install_exit):
                result = subprocess.run(
                    ["bash", "-c", '''
source "$1"
output="$(cat)"
# Only replace the remote status provider; use the real health validation.
check_ticketwatch() { ticketwatch_status_is_healthy "$output"; }
trap 'ticketwatch_exit_check "$?"' EXIT
exit "$2"
''', "bash", str(library), str(install_exit)],
                    input=output, capture_output=True, text=True,
                )
                self.assertEqual(result.returncode, expected, result.stderr)

    def test_conflicting_configuration_is_preserved_without_partial_writes(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            target = root / "etc/docker/daemon.json"
            target.parent.mkdir(parents=True)
            original = '{"log-driver":"journald"}\n'
            target.write_text(original)
            result = self.run_script("--render", directory)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Conflicting configuration", result.stderr)
            self.assertEqual(target.read_text(), original)
            self.assertFalse((root / "etc/apt/apt.conf.d/99-vps-security").exists())

    def test_symlink_destination_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            outside = root / "outside.json"
            outside.write_text("{}")
            target = root / "etc/docker/daemon.json"
            target.parent.mkdir(parents=True)
            target.symlink_to(outside)
            result = self.run_script("--render", directory)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Symlink destination refused", result.stderr)
            self.assertEqual(outside.read_text(), "{}")

    def test_no_arguments_or_unknown_arguments_cannot_apply(self):
        for args in [(), ("--unknown",), ("--apply", "unexpected")]:
            with self.subTest(args=args):
                result = self.run_script(*args)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn("Usage:", result.stderr)


if __name__ == "__main__":
    unittest.main()
