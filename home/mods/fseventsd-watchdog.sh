#!/bin/sh
# Restarts fseventsd once its memory passes 2 GB. On macOS 27 it leaks up
# to tens of GB against Apple's 30 MB budget, likely under file churn such
# as agents' builds. launchd starts it again at once.
#
# Runs as root every 10 minutes (see fseventsd-watchdog.nix), with
# launchd's PATH, so the tools below are Apple's, not GNU's.
set -eu
limit_mb=2048

pid=$(pgrep -x -U 0 fseventsd) || exit 0

# What Activity Monitor calls Memory: resident, compressed and swapped
bytes=$(footprint -f bytes --noCategories -p "$pid" |
  sed -n 's/^ *phys_footprint: \([0-9]*\) B$/\1/p')
if [ -z "$bytes" ]; then
  echo "$(date): can't read the footprint of fseventsd ($pid)"
  exit 1
fi
mb=$((bytes / 1048576))
[ "$mb" -ge "$limit_mb" ] || exit 0

# Restart at most once an hour. `ps` prints the elapsed time as
# [[dd-]hh:]mm:ss, so skip while it has no hours field.
case $(ps -o etime= -p "$pid") in
  *-* | *:*:*) ;;
  *) exit 0 ;;
esac

echo "$(date): fseventsd ($pid) is at $mb MB; restarting it"
kill -TERM "$pid"
i=0
while kill -0 "$pid" 2>/dev/null && [ "$i" -lt 10 ]; do
  sleep 1
  i=$((i + 1))
done
if kill -0 "$pid" 2>/dev/null; then
  echo "$(date): fseventsd ($pid) ignored TERM; killing it"
  kill -KILL "$pid"
fi
