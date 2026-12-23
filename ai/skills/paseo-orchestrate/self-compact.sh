#!/bin/sh
# Compacts the calling Paseo agent once its turn ends. Returns at once. In
# the background, it waits until Paseo shows the agent idle on two checks 4
# seconds apart, then sends the agent `/compact <what to keep>`. It gives up
# after 30 minutes.
#
# Usage: self-compact.sh [what the summary must keep]
set -eu

if [ "${1:-}" != --wait ]; then
  : "${PASEO_AGENT_ID:?self-compact.sh: run it from a Paseo agent}"
  # Codex kills a command's process group once the command returns. So the
  # waiter runs in a session of its own, and this script returns only after
  # the waiter has left the group.
  perl -MPOSIX -e 'pipe(R, W); if (fork) { close W; <R>; exit }
    close R; setsid(); close W; exec @ARGV' \
    "$0" --wait "$PASEO_AGENT_ID" "${1:-}" </dev/null >/dev/null 2>&1
  exit 0
fi
me=$2
keep=$3
# A `/compact` sent in an agent's name arrives as text, not as a command
unset PASEO_AGENT_ID

deadline=$(($(date +%s) + 1800))
idle=0
while [ "$(date +%s)" -lt "$deadline" ]; do
  status=$(paseo ls -g --json 2>/dev/null \
    | jq -r --arg id "$me" '.[] | select(.id == $id) | .status')
  if [ "$status" = idle ]; then idle=$((idle + 1)); else idle=0; fi
  [ "$idle" -lt 2 ] || exec paseo send "$me" "/compact${keep:+ $keep}"
  sleep 4
done
