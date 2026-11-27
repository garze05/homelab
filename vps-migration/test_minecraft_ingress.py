"""Safety checks for the Minecraft-only relay and private Crafty backend."""
import configparser
from pathlib import Path
import subprocess
import unittest

HERE = Path(__file__).parent


class MinecraftIngressTests(unittest.TestCase):
    def test_public_socket_is_only_minecraft_tcp(self):
        path = HERE / "minecraft-public.socket"
        self.assertTrue(path.exists(), "Minecraft socket missing")
        unit = configparser.ConfigParser()
        unit.read(path)
        self.assertEqual(unit["Socket"]["ListenStream"], "204.152.222.15:25565")
        self.assertNotIn("ListenDatagram", unit["Socket"])

    def test_relay_cannot_forward_to_the_panel(self):
        path = HERE / "minecraft-public.service"
        self.assertTrue(path.exists(), "Minecraft relay missing")
        unit = configparser.ConfigParser()
        unit.read(path)
        self.assertEqual(unit["Service"]["ExecStart"],
                         "/usr/lib/systemd/systemd-socket-proxyd 192.168.1.105:25565")
        self.assertEqual(unit["Service"]["DynamicUser"], "yes")

    def test_installer_rejects_unknown_actions_before_root_operations(self):
        for args in [[], ["--unknown"], ["--apply", "extra"]]:
            result = subprocess.run(
                ["bash", str(HERE / "install-minecraft-ingress.sh"), *args],
                capture_output=True, text=True,
            )
            self.assertNotEqual(result.returncode, 0)
            self.assertIn("Usage:", result.stderr)


if __name__ == "__main__":
    unittest.main()
