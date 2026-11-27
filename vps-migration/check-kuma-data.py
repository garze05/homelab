#!/usr/bin/env python3
"""Read-only validation before deploying existing Kuma state. Never prints secrets."""
import json
from pathlib import Path
import sqlite3
import sys


def validate_data(directory):
    root = Path(directory)
    database = root / "kuma.db"
    if root.is_symlink() or not root.is_dir() or not database.is_file():
        raise ValueError("Missing Kuma data directory or database")
    if any(path.is_symlink() for path in root.rglob("*")):
        raise ValueError("Symlinks are not allowed in staged Kuma data")
    try:
        connection = sqlite3.connect(database.resolve().as_uri() + "?mode=ro", uri=True)
        try:
            connection.execute("PRAGMA query_only=ON")
            if connection.execute("PRAGMA quick_check").fetchall() != [("ok",)]:
                raise ValueError("SQLite integrity check failed")
            counts = {
                "users": connection.execute("SELECT count(*) FROM user").fetchone()[0],
                "monitors": connection.execute("SELECT count(*) FROM monitor").fetchone()[0],
            }
        finally:
            connection.close()
    except sqlite3.Error as error:
        raise ValueError("Invalid SQLite database or missing Kuma tables") from error
    if counts["users"] < 1 or counts["monitors"] < 1:
        raise ValueError("Empty installation: existing users and monitors are required")
    return counts


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python3 check-kuma-data.py DIRECTORY")
    try:
        print(json.dumps(validate_data(sys.argv[1])))
    except (ValueError, OSError) as error:
        sys.exit(str(error))
