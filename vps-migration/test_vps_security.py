"""Validate SSH precedence using a real parser and an ephemeral, unused host key."""
from pathlib import Path
import subprocess
import tempfile
import unittest


HERE = Path(__file__).parent
POLICY = HERE / "config/etc/ssh/sshd_config.d/00-homelab-hardening.conf"


class VpsSecurityTests(unittest.TestCase):
    def test_key_only_policy_wins_without_disabling_ssh_tunnels(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            key = root / "unused-host-key"
            subprocess.run(
                ["ssh-keygen", "-q", "-t", "ed25519", "-N", "", "-f", str(key)],
                check=True, capture_output=True,
            )
            config = root / "sshd_config"
            config.write_text(
                f'HostKey "{key}"\nInclude "{POLICY}"\n'
                "PermitRootLogin yes\nPasswordAuthentication yes\n"
                "KbdInteractiveAuthentication yes\nPubkeyAuthentication no\n"
            )
            for user in ("garze05", "root"):
                result = subprocess.run(
                    ["/usr/sbin/sshd", "-T", "-f", str(config), "-C",
                     f"user={user},host=client,addr=198.51.100.2"],
                    capture_output=True, text=True,
                )
                self.assertEqual(result.returncode, 0, result.stderr)
                actual = dict(line.split(" ", 1) for line in result.stdout.splitlines())
                expected = {
                    "permitrootlogin": "no",
                    "passwordauthentication": "no",
                    "kbdinteractiveauthentication": "no",
                    "pubkeyauthentication": "yes",
                    "authenticationmethods": "publickey",
                    "permitemptypasswords": "no",
                    "allowtcpforwarding": "yes",
                }
                for name, value in expected.items():
                    self.assertEqual(actual[name], value, name)

    def test_security_installer_rejects_invalid_actions_before_privileged_work(self):
        for args in [(), ("--unknown",), ("--apply", "unexpected")]:
            result = subprocess.run(
                ["bash", str(HERE / "phase4-vps-security.sh"), *args],
                capture_output=True, text=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Usage:", result.stderr)


if __name__ == "__main__":
    unittest.main()
