#!/usr/bin/env bash
set -euo pipefail

# Write the `claude-confidential` Paseo provider (see confidential.nix)
# and Paseo's naming list into ~/.paseo/config.json. Runs on
# home-manager activation. The JSON is merged key by key, so re-running
# is safe.
#
# Env:
#   PASEO_BIN         paseo binary, used to reload the daemon if running
#   UNCENSORED_MODEL  router model ID of the uncensored route
#   WRAPPER           absolute path of the deepseek-confidential wrapper

env_file="$HOME/env/sensitive.sh"
# shellcheck disable=SC1090
[ -f "$env_file" ] && . "$env_file"
tinfoil_key="${TINFOIL_API_KEY:-}"
if [ -z "$tinfoil_key" ]; then
  echo "confidential-sync: TINFOIL_API_KEY not set in $env_file; skipping"
  exit 0
fi

paseo_home="${PASEO_HOME:-$HOME/.paseo}"
paseo_cfg="$paseo_home/config.json"
mkdir -p "$paseo_home"
[ -s "$paseo_cfg" ] || echo '{ "version": 1 }' > "$paseo_cfg"

# Paseo passes provider env literally, so the key is written in.
# `models` replaces the inherited Claude list with the router's routes.
#
# The naming list is tried in order. Content of a `confidential`
# provider skips the entries of unmarked providers (see confidential.nix).
tmp=$(mktemp)
jq --indent 2 --arg tinfoil "$tinfoil_key" --arg wrapper "$WRAPPER" \
  --arg uncensored "$UNCENSORED_MODEL" '
  .agents.metadataGeneration.providers = [
    { provider: "claude", model: "claude-haiku-5-5" },
    { provider: "claude-confidential",
      model: "tinfoil,deepseek-v4-1-flash" }
  ]
  | .agents.providers."claude-confidential" = {
    extends: "claude",
    label: "Claude Code (confidential)",
    description: ("Claude Code on DeepSeek V4.1 Flash inside Tinfoil and "
      + "Maple enclaves, via claude-code-router"),
    confidential: true,
    command: [$wrapper],
    env: { TINFOIL_API_KEY: $tinfoil },
    models: [
      { id: "tinfoil,deepseek-v4-1-flash",
        label: "DeepSeek V4.1 Flash (Tinfoil)" },
      { id: "tinfoil,deepseek-v4-1-flash-1214",
        label: "DeepSeek V4.1 Flash 1214 (Tinfoil)" },
      { id: "maple,deepseek-v4-1-flash",
        label: "DeepSeek V4.1 Flash (Maple)" },
      { id: $uncensored,
        label: "DeepSeek V4.1 Flash Abliterated (Maple)" }
    ]
  }
' "$paseo_cfg" > "$tmp"
mv "$tmp" "$paseo_cfg"

# Pick up the provider changes if a daemon is running.
timeout 10 "$PASEO_BIN" reload > /dev/null 2>&1 || true
