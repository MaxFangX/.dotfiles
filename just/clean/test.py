"""Run the source recipes against disposable caches with python3 -I test.py."""

import fcntl
import os
import subprocess
import time
import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

REPO = Path(__file__).resolve().parents[2]


class CleanTest(unittest.TestCase):
    def setUp(self):
        home = TemporaryDirectory()
        self.addCleanup(home.cleanup)
        self.home = Path(home.name)
        # Refuse to run the old default, which touches paths outside HOME.
        plan = self.just("--dry-run", "clean").splitlines()
        self.assertEqual(plan, [f"{REPO}/just/clean/clean.sh safe"])

    def just(self, *args):
        return subprocess.check_output(
            ["just", *args],
            cwd=REPO,
            env=dict(os.environ, HOME=str(self.home)),
            stderr=subprocess.STDOUT,
            text=True,
            timeout=15,
        )

    def cache(self, project):
        root = self.home / project / "target"
        profile = root / "debug"
        cache = profile / "incremental"
        (cache / "crate").mkdir(parents=True)
        (cache / "crate/data").touch()
        (root / "CACHEDIR.TAG").touch()
        (profile / ".cargo-lock").touch()
        (profile / "binary").touch()
        return cache

    def age(self):
        old = time.time() - 5 * 86400
        for path in self.home.rglob("*"):
            os.utime(path, (old, old))

    def test_default(self):
        idle = self.cache("idle project")
        busy = self.cache("busy")
        recent = self.cache("recent")
        dependencies = self.home / "app/node_modules"
        dependencies.mkdir(parents=True)
        (dependencies.parent / "package.json").touch()
        backup = self.home / ".claude/transcript-originals/old"
        backup.mkdir(parents=True)
        self.age()
        (recent / "crate/data").touch()
        new = backup.with_name("new")
        new.mkdir()

        with (busy.parent / ".cargo-lock").open("r+b") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            preview = self.just("clean", "preview")
            self.assertIn(str(idle), preview)
            self.assertIn(str(backup), preview)
            self.assertNotIn(str(recent), preview)
            self.assertTrue(idle.exists())
            self.assertTrue(backup.exists())
            self.assertIn("skip busy", self.just("clean"))

        self.assertFalse(idle.exists())
        self.assertFalse(backup.exists())
        for path in (busy, recent, new, dependencies, idle.parent / "binary"):
            self.assertTrue(path.exists(), path)

    def test_unmarked_and_linked(self):
        cache = self.cache("missing lock")
        (cache.parent / ".cargo-lock").unlink()
        linked = self.cache("linked")
        outside = self.home / "other"
        linked.rename(outside)
        linked.symlink_to(outside, target_is_directory=True)
        self.age()
        self.just("clean")
        self.assertTrue(cache.exists())
        self.assertTrue(linked.is_symlink())
        self.assertTrue((outside / "crate/data").exists())

    def test_full_cleanup_is_explicit(self):
        plan = self.just("--dry-run", "clean", "all", "7")
        self.assertIn("clean.sh build 7", plan)
        self.assertIn("clean.sh caches", plan)
        self.assertIn("clean.sh nix", plan)


if __name__ == "__main__":
    unittest.main()
