#!/usr/bin/python3 -I
"""Reboot once the Paseo agents are quiet, and sooner for a dangerous hole.

reboot-when-quiet.timer runs this as root every minute. A reboot is pending
once Ubuntu asks for one after an update, or once the machine has been up for 7
days. It happens as soon as no agent has run for 5 minutes, or at a deadline
that no agent or person needs to act on:

- 1 hour, if the new kernel fixes a hole on CISA's list of holes known to be
  exploited.
- 24 hours, then the next 04:00 UTC, if it fixes one that Ubuntu rates critical
  and that works over the network without a login. Most kernel updates fix
  some, usually in parts we don't use. So the owner agent is asked to check
  them, and `--reviewed` lifts this deadline. It also applies if the lists
  can't be read.
- 7 days, then the next 04:00 UTC, for everything else.

Only the kernel is checked, as needrestart restarts most patched services when
they are installed. Agents are told on lexe-projects' message board.

setup-quiet-reboots.sh installs this. Edit it in the repo, then run that again.
"""

import argparse
import concurrent.futures
import datetime as dt
import fcntl
import glob
import gzip
import json
import os
import re
import subprocess
import sys
import time
import urllib.request

AGENT_USER = "dev"
AGENT_HOME = "/home/dev"
# The agent that checks critical holes, by its title in Paseo.
OWNER = "[H: dotfiles]"

MINUTE, HOUR, DAY = 60, 3600, 24 * 3600
QUIET = 5 * MINUTE
MAX_UPTIME = 7 * DAY
MAX_WAIT = 7 * DAY
CRITICAL_WAIT = DAY
EXPLOITED_WAIT = HOUR
NOTICE = 30 * MINUTE
CHECK_EVERY = 6 * HOUR
CHECK_RETRY = 30 * MINUTE
CHECK_BUDGET = 2 * MINUTE

REQUIRED = "/run/reboot-required"
# In /run, so a reboot clears it.
STATE_DIR = "/run/reboot-when-quiet"

KEV_URL = (
    "https://raw.githubusercontent.com/cisagov/kev-data/main/"
    "known_exploited_vulnerabilities.json"
)
OSV_URL = "https://api.osv.dev/v1/vulns/UBUNTU-"


# --- What the pending kernel fixes ---


def version_key(version):
    return [int(n) for n in re.findall(r"\d+", version)]


def running_kernel():
    """The running kernel's package version, e.g. `6.8.0-163.163`."""
    with open("/proc/version_signature") as f:
        return re.match(r"Ubuntu (\S+?)-[a-z]", f.read())[1]


def fixed_since(changelog, running):
    """The CVEs that a kernel changelog, newest first, fixes after `running`."""
    cves = set()
    for line in changelog:
        if entry := re.match(r"linux\S* \((\S+)\)", line):
            if version_key(entry[1]) <= version_key(running):
                break
        cves.update(re.findall(r"CVE-\d+-\d+", line))
    return cves


def pending_cves():
    """The CVEs fixed by installed kernels newer than the running one."""
    running = running_kernel()
    cves = set()
    docs = "/usr/share/doc/linux-modules-[0-9]*/changelog.Debian.gz"
    paths = glob.glob(docs)
    if not paths:
        raise FileNotFoundError(docs)
    for path in paths:
        with gzip.open(path, "rt", errors="replace") as changelog:
            cves |= fixed_since(changelog, running)
    return cves


def fetch(url):
    with urllib.request.urlopen(url, timeout=20) as response:
        return json.load(response)


def is_critical(osv):
    """Rated critical by Ubuntu, and open to the network without a login."""
    scores = [(s["type"], s["score"]) for s in osv.get("severity", [])]
    return ("Ubuntu", "critical") in scores and any(
        "/AV:N/" in score and "/PR:N/" in score for _, score in scores
    )


def check_cves(cves):
    """Return the exploited and the critical ones. Raises if it can't tell."""
    if not cves:
        return [], []
    listed = {v["cveID"] for v in fetch(KEV_URL)["vulnerabilities"]}
    if not listed:
        raise ValueError("CISA's list is empty")

    pool = concurrent.futures.ThreadPoolExecutor(16)
    try:
        details = pool.map(
            lambda cve: (cve, fetch(OSV_URL + cve)),
            cves,
            timeout=CHECK_BUDGET,
        )
        critical = [cve for cve, osv in details if is_critical(osv)]
    except Exception as err:
        # Don't lose what CISA's list already told us.
        if cves & listed:
            log(f"could not rate the holes: {err!r}")
            return sorted(cves & listed), []
        raise
    finally:
        pool.shutdown(wait=False, cancel_futures=True)
    return sorted(cves & listed), sorted(critical)


# --- The deadline ---


def next_4am(t):
    day = dt.datetime.fromtimestamp(t, dt.timezone.utc)
    at = day.replace(hour=4, minute=0, second=0, microsecond=0)
    return int(at.timestamp()) + (DAY if at < day else 0)


def unreviewed(state):
    return sorted(set(state.get("critical", [])) - set(state["reviewed"]))


def decide(state):
    """Return the deadline and why, for the earliest limit that applies."""
    limits = [(next_4am(state["since"] + MAX_WAIT), state["reason"])]
    if forced := state.get("forced"):
        limits.append((forced["at"], f"forced: {forced['why']}"))
    if exploited := state.get("exploited"):
        why = f"fixes holes that are being exploited: {names(exploited)}"
        limits.append((state["exploited_at"] + EXPLOITED_WAIT, why))
    if critical := unreviewed(state):
        why = f"fixes critical network holes, unreviewed: {names(critical)}"
        limits.append((next_4am(state["critical_at"] + CRITICAL_WAIT), why))
    if state["unknown"]:
        why = "the holes it fixes could not be checked"
        limits.append((next_4am(state["since"] + CRITICAL_WAIT), why))
    return min(limits)


def names(cves, limit=12):
    more = f" and {len(cves) - limit} more" if len(cves) > limit else ""
    return ", ".join(cves[:limit]) + more


# --- The machine ---


def log(message):
    print(f"<5>{message}", flush=True)


def as_agent_user(*command, stdin=None):
    """Time-limited, so that a hung Paseo can't hold up a deadline."""
    path = f"{AGENT_HOME}/.nix-profile/bin:/usr/local/bin:/usr/bin:/bin"
    env = ["env", f"HOME={AGENT_HOME}", f"PATH={path}"]
    return subprocess.run(
        ["runuser", "-u", AGENT_USER, "--", *env, *command],
        input=stdin, stdout=subprocess.PIPE, text=True, timeout=30, check=True,
    ).stdout


def list_agents():
    """The agents that aren't archived, or `None` if Paseo doesn't answer."""
    try:
        return json.loads(as_agent_user("paseo", "ls", "--json"))
    except (subprocess.SubprocessError, ValueError) as err:
        log(f"could not list the agents: {err!r}")
        return None


def post(message):
    """Post to the board. Only logs a failure: a reboot can't depend on it."""
    log(message)
    board = f"{AGENT_HOME}/.local/bin/lexe-board"
    header = "**[reboot-when-quiet] {now}** to every agent on the Hetzner box: "
    try:
        as_agent_user(board, "post", stdin=f"{header}{message}\n")
    except subprocess.SubprocessError as err:
        log(f"could not post to the board: {err!r}")


def ask_owner(cves, deadline):
    message = f"""\
[Automated: reboot-when-quiet, not Max] The pending kernel fixes holes that \
Ubuntu rates critical and that work over the network without a login: \
{", ".join(cves)}. Check whether this box is exposed: is the code loaded or \
loadable (`lsmod`, kernel config), and can it be reached from outside? Then \
run one of these:
- Exposed, or unsure: `sudo reboot-when-quiet --now "<why>"` reboots in 30 \
minutes.
- Not exposed: `sudo reboot-when-quiet --reviewed "<why>"` goes back to the \
7-day limit.
If you do neither, the box reboots by {utc(deadline)}."""
    ids = [a["id"] for a in list_agents() or [] if a["name"] == OWNER]
    if not ids:
        log(f"no agent is called {OWNER}")
    for agent in ids[:1]:
        try:
            as_agent_user(
                "paseo", "send", "--no-wait", "--behavior", "steer-or-start",
                agent, message,
            )
        except subprocess.SubprocessError as err:
            log(f"could not ask {OWNER}: {err!r}")


def upgrade_running():
    show = ["systemctl", "show", "-P", "ActiveState"]
    unit = "apt-daily-upgrade.service"
    active = subprocess.run([*show, unit], capture_output=True, text=True)
    return active.stdout.strip() == "activating"


def uptime():
    with open("/proc/uptime") as f:
        return float(f.read().split()[0])


def reboot():
    subprocess.run(["systemctl", "reboot"], check=True)


def utc(t):
    return time.strftime("%Y-%m-%d %H:%M UTC", time.gmtime(t))


# --- The timer's run ---


def update_check(state, now):
    """Check what the pending kernel fixes, every few hours."""
    if now < state.get("next_check", 0):
        return
    try:
        exploited, critical = check_cves(pending_cves())
    except Exception as err:
        log(f"could not check the holes: {err!r}")
        state["next_check"] = now + CHECK_RETRY
        return
    state["next_check"] = now + CHECK_EVERY
    state["unknown"] = False

    # Each limit counts from when its holes were first seen.
    if exploited and not state.get("exploited"):
        state["exploited_at"] = now
    had = unreviewed(state)
    state.update(exploited=exploited, critical=critical)
    if unreviewed(state) and not had:
        state["critical_at"] = now


def run(state, now):
    """Update `state` in place, and reboot if it's time."""
    required = os.path.exists(REQUIRED)
    if not (required or uptime() >= MAX_UPTIME or state.get("forced")):
        state.clear()
        return
    if "since" not in state:
        state.update(since=now, reviewed=[], unknown=False)
    state["reason"] = "installed updates" if required else "weekly clean start"
    if required:
        if "next_check" not in state:
            state["unknown"] = True
        update_check(state, now)

    deadline, why = decide(state)
    if state.get("announced") != [deadline, why]:
        state["announced"] = [deadline, why]
        post(
            f"REBOOT PENDING ({why}). The box reboots, with no further "
            "notice, once no agent on it has run for 5 minutes. If that "
            f"doesn't happen, it reboots at {utc(deadline)} regardless. A "
            "reboot stops every agent and build, and empties /tmp. If it "
            "can't wait, any agent can run "
            '`sudo reboot-when-quiet --now "<why>"`.'
        )
    critical = unreviewed(state)
    if critical and state.get("asked") != critical:
        state["asked"] = critical
        ask_owner(critical, deadline)
    if now >= deadline - NOTICE and state.get("noticed") != deadline:
        state["noticed"] = deadline
        post(
            f"REBOOT AT {utc(deadline)}, even if agents are running ({why}). "
            "Save your work and your workers' state now."
        )

    # Never interrupt an upgrade halfway.
    if upgrade_running():
        state.pop("quiet", None)
    elif now >= deadline:
        log(f"deadline reached, rebooting ({why})")
        reboot()
    else:
        agents = list_agents()
        if agents is None or any(a["status"] == "running" for a in agents):
            state.pop("quiet", None)
        elif now - state.setdefault("quiet", now) >= QUIET:
            log("no agent has run for 5 minutes, rebooting")
            reboot()


def main():
    parser = argparse.ArgumentParser(
        prog="reboot-when-quiet",
        description="Reboot once the Paseo agents are quiet. "
        "With no option, does one check, as the timer does every minute.",
    )
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--now", metavar="WHY", help="reboot in 30 minutes")
    group.add_argument(
        "--reviewed",
        metavar="WHY",
        help="the critical holes found don't affect this box",
    )
    group.add_argument("--status", action="store_true", help="print the state")
    args = parser.parse_args()
    if os.geteuid() != 0:
        sys.exit("Error: must be run as root (use sudo)")

    os.makedirs(STATE_DIR, exist_ok=True)
    with open(f"{STATE_DIR}/lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        path = f"{STATE_DIR}/state.json"
        try:
            with open(path) as f:
                state = json.load(f)
        except FileNotFoundError:
            state = {}
        if args.status:
            print(json.dumps(state, indent=2))
            return

        now = int(time.time())
        if args.now:
            state["forced"] = {"at": now + NOTICE, "why": args.now}
        if args.reviewed:
            critical = unreviewed(state) if state else []
            if not critical:
                sys.exit("Error: no critical holes wait for a review")
            state["reviewed"] += critical
            post(f"{names(critical)} reviewed, not exposed: {args.reviewed}")
        # Save even after a crash, or the next run would post it all again.
        try:
            run(state, now)
        finally:
            with open(f"{path}.new", "w") as f:
                json.dump(state, f)
            os.replace(f"{path}.new", path)


if __name__ == "__main__":
    main()
