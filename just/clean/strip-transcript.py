#!/usr/bin/env python3
"""Strips Claude Code's copies of its API requests from session transcripts.

Claude Code writes each piece of an API request into the session's
transcript as an `api-request-blob` line, and writes the whole context
again after every compaction. In a long session these lines are nearly all
of the file. A session still resumes once they are removed, and Claude Code
then writes its current context again.

Usage: strip-transcript.py <session id or transcript path>...

Skips a session if a running Claude process was started with its id, or if
its transcript changes during the strip. A process started with `--continue`
names no session, so it is not detected. Each original is kept under
~/.claude/transcript-originals/<time>/, which `just clean transcripts`
deletes after 3 days.
"""

import json
import os
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

BLOB_TYPE = b"api-request-blob"
# Claude Code writes `type` as a line's first key. `is_blob` parses the
# line in case the key order changes.
BLOB_PREFIX = b'{"type":"' + BLOB_TYPE + b'"'
CLAUDE_DIR = Path.home() / ".claude"
ORIGINALS = CLAUDE_DIR / "transcript-originals"
SESSION_FLAG = re.compile(
    r"(?:^|\s)(?:--resume|-r|--session-id)[ =]([0-9a-f-]{36})"
)


class Skip(Exception):
    """A transcript left as it is, for the reason given."""


def is_blob(line: bytes) -> bool:
    if line.startswith(BLOB_PREFIX):
        return True
    if BLOB_TYPE not in line:
        return False
    try:
        entry = json.loads(line)
    except ValueError:
        return False
    return isinstance(entry, dict) and entry.get("type") == BLOB_TYPE.decode()


def resolve(arg: str) -> Path:
    if Path(arg).is_file():
        return Path(arg)
    matches = list((CLAUDE_DIR / "projects").glob(f"*/{arg}.jsonl"))
    if len(matches) != 1:
        sys.exit(f"error: {len(matches)} transcripts match {arg}")
    return matches[0]


def running_sessions() -> set[str]:
    """Ids of the sessions that running processes were started to resume."""
    ps = subprocess.run(
        ["ps", "-Ao", "args="], capture_output=True, text=True, check=True
    )
    return set(SESSION_FLAG.findall(ps.stdout))


def strip(path: Path, kept: Path) -> None:
    """Rewrites `path` without blob lines, linking the original at `kept`."""
    before = path.stat()
    fd, tmp = tempfile.mkstemp(dir=path.parent, prefix=f".{path.name}.")
    try:
        with open(path, "rb", buffering=1 << 20) as src, open(
            fd, "wb", buffering=1 << 20
        ) as dst:
            for line in src:
                if not is_blob(line):
                    dst.write(line)
            dst.flush()
            os.fsync(dst.fileno())

        version = lambda st: (st.st_size, st.st_mtime_ns)
        if version(path.stat()) != version(before):
            raise Skip("it changed while stripped")
        os.chmod(tmp, before.st_mode & 0o7777)
        # Keep the mtime, which orders the sessions `claude --resume` lists
        os.utime(tmp, ns=(before.st_atime_ns, before.st_mtime_ns))
        kept.parent.mkdir(parents=True, exist_ok=True)
        os.link(path, kept)
        os.replace(tmp, path)
    finally:
        if os.path.exists(tmp):
            os.unlink(tmp)


def main() -> None:
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    paths = [resolve(arg) for arg in sys.argv[1:]]
    running = running_sessions()
    kept_dir = ORIGINALS / time.strftime("%Y-%m-%dT%H%M%S")

    mb = lambda size: f"{size / 1e6:,.0f} MB"
    skipped = 0
    for path in paths:
        size = path.stat().st_size
        try:
            if path.stem in running:
                raise Skip("its Claude process is running")
            strip(path, kept_dir / path.parent.name / path.name)
        except Skip as reason:
            print(f"skip {path}: {reason}", file=sys.stderr)
            skipped += 1
            continue
        print(f"{path}: {mb(size)} -> {mb(path.stat().st_size)}")

    if kept_dir.exists():
        print(f"Originals kept in {kept_dir}")
    sys.exit(skipped > 0)


if __name__ == "__main__":
    main()
