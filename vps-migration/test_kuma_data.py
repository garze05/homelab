"""Exercise validation against real temporary SQLite databases."""
import importlib.util
from pathlib import Path
import sqlite3
import tempfile
import unittest


MODULE = Path(__file__).with_name("check-kuma-data.py")


class KumaDataTests(unittest.TestCase):
    def validate(self, path):
        spec = importlib.util.spec_from_file_location("check_kuma_data", MODULE)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        return module.validate_data(path)

    def make_database(self, path, users=1, monitors=8):
        with sqlite3.connect(path / "kuma.db") as db:
            db.execute("CREATE TABLE user(id INTEGER PRIMARY KEY)")
            db.execute("CREATE TABLE monitor(id INTEGER PRIMARY KEY)")
            db.executemany("INSERT INTO user VALUES (?)", [(i,) for i in range(users)])
            db.executemany("INSERT INTO monitor VALUES (?)", [(i,) for i in range(monitors)])

    def test_validates_existing_users_and_monitors_without_modification(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.make_database(root)
            before = (root / "kuma.db").read_bytes()
            self.assertEqual(self.validate(root), {"users": 1, "monitors": 8})
            self.assertEqual((root / "kuma.db").read_bytes(), before)

    def test_missing_database_is_not_created(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with self.assertRaises(ValueError):
                self.validate(root)
            self.assertFalse((root / "kuma.db").exists())

    def test_corruption_or_empty_installation_is_rejected(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            (root / "kuma.db").write_bytes(b"not a database")
            with self.assertRaises(ValueError):
                self.validate(root)
            (root / "kuma.db").unlink()
            self.make_database(root, users=0)
            with self.assertRaises(ValueError):
                self.validate(root)

    def test_symlinks_are_not_followed(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            self.make_database(root)
            (root / "outside-link").symlink_to("/etc/passwd")
            with self.assertRaises(ValueError):
                self.validate(root)


if __name__ == "__main__":
    unittest.main()
