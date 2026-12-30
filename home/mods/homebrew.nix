# Declarative Homebrew management for macOS.
# Modules add packages via `homebrew.{taps,brews,casks}` and lists merge.
# On activation, generates a Brewfile, then runs `brew bundle` and
# `brew bundle cleanup`.
{ config, lib, pkgs, ... }:
let
  cfg = config.homebrew;
  hasAny = cfg.taps != [] || cfg.brews != [] || cfg.casks != [];
in
{
  options.homebrew = {
    taps = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Homebrew taps to add";
    };
    brews = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Homebrew formulae to install";
    };
    casks = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Homebrew casks to install";
    };
  };

  config = lib.mkIf (pkgs.stdenv.isDarwin && hasAny) {
    home.activation.brewBundle =
      lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        if [[ ''${HMS_SKIP_BREW:-} == 1 ]]; then
          echo "Skipping Homebrew (--skip-brew)"
        else
          brew=/opt/homebrew/bin/brew

          # Declared taps are trusted via the Brewfile, since cleanup resets
          # brew's trust store to it. Untrusted formulae can't load, so
          # cleanup would remove their deps.
          BREWFILE=$(mktemp)
          printf '%s\n' \
            ${lib.escapeShellArgs (
              (map (t: ''tap "${t}", trusted: true'') cfg.taps) ++
              (map (b: ''brew "${b}"'') cfg.brews) ++
              (map (c: ''cask "${c}"'') cfg.casks)
            )} \
            > "$BREWFILE"

          # `--cleanup` is a deprecated flag; it's now a subcommand.
          $brew bundle install --file="$BREWFILE"
          $brew bundle cleanup --file="$BREWFILE" --force
          rm "$BREWFILE"
        fi
      '';
  };
}
