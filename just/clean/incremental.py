"""Prune cold Rust incremental caches without racing Cargo."""

import argparse
import fcntl
import stat
import subprocess
import sys
import time
from contextlib import ExitStack
from pathlib import Path
from tempfile import TemporaryDirectory


def profiles(target: Path):
    # Cross-compilation and separate targets like target/lsp add one level.
    for root in [target, *target.iterdir()]:
        if root.is_symlink() or not (root / "CACHEDIR.TAG").is_file():
            continue
        for name in ("debug", "release"):
            profile = root / name
            if profile.is_dir() and not profile.is_symlink():
                yield profile


def cold(path: Path, cutoff: float, device: int) -> bool:
    info = path.lstat()
    if info.st_dev != device or info.st_mtime >= cutoff:
        return False
    if stat.S_ISDIR(info.st_mode):
        return all(cold(child, cutoff, device) for child in path.iterdir())
    return stat.S_ISREG(info.st_mode)


def clean(profile: Path, cutoff: float, preview: bool) -> None:
    cache = profile / "incremental"
    lock = profile / ".cargo-lock"
    if not cache.is_dir() or cache.is_symlink():
        return
    if not lock.is_file() or lock.is_symlink():
        return

    # Release Cargo's lock before removing the renamed tree. A build
    # starting during deletion can immediately create a fresh cache.
    with ExitStack() as trash, lock.open("r+b") as handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            print(f"skip busy {profile}")
            return
        device = profile.stat().st_dev
        if not any(cache.iterdir()) or not cold(cache, cutoff, device):
            return
        if not preview:
            tmp = trash.enter_context(TemporaryDirectory(dir=profile))
            cache.rename(Path(tmp) / "incremental")
            print(f"rm {cache}")
    if preview:
        subprocess.run(["du", "-sh", cache], check=True)


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("preview", "safe"))
    parser.add_argument("targets", type=Path, nargs="*")
    args = parser.parse_args()

    cutoff = time.time() - 24 * 3600
    for target in args.targets:
        try:
            for profile in profiles(target):
                clean(profile, cutoff, args.action == "preview")
        except OSError as error:
            print(f"skip {target}: {error}", file=sys.stderr)


if __name__ == "__main__":
    main()
