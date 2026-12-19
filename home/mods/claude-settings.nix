# Claude Code settings, merged into ~/.claude/settings.json.
#
# Claude Code rewrites settings.json freely (`/effort` and friends), so
# home-manager can't own it (see the note in core.nix). Instead core.nix
# and hosts set `claude.settings` and the keys are merged in on
# activation, leaving the rest of the file alone. iTerm2 adds hooks of its
# own, so each hook group under `hooks` is appended to its event's list,
# unless the list already holds the group. A key or a hook removed here
# stays in the file until removed by hand.
{ config, lib, pkgs, ... }:
let
  cfg = config.claude.settings;
in
{
  options.claude.settings = lib.mkOption {
    # Merges nested keys, so two modules can each set some of `env`.
    type = lib.types.attrsOf lib.types.anything;
    default = { };
    description = "Keys merged into ~/.claude/settings.json on activation.";
    example = { cleanupPeriodDays = 1095; };
  };

  config.home.activation.claudeSettings = lib.mkIf (cfg != { }) (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      cfg="$HOME/.claude/settings.json"
      mkdir -p "$HOME/.claude"
      [ -s "$cfg" ] || echo '{}' > "$cfg"
      tmp=$(mktemp)
      ${pkgs.jq}/bin/jq --indent 2 \
        --argjson s ${lib.escapeShellArg (builtins.toJSON cfg)} \
        '. * ($s | del(.hooks))
        | reduce ($s.hooks // {} | to_entries[]) as $e (.;
            (.hooks[$e.key] // []) as $cur
            | .hooks[$e.key] = $cur
              + [$e.value[] | select(. as $g | any($cur[]; . == $g) | not)])' \
        "$cfg" > "$tmp" && mv "$tmp" "$cfg"
    ''
  );
}
