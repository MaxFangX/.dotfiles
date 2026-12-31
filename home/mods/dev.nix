# General dev tooling — LSP, formatters, direnv.
# Not suitable for security-critical machines.
{
  config,
  lib,
  pkgs,
  antigravity-cli,
  claude-code,
  goose,
  rsync,
  ...
}:
let
  # Shell code that exports the secret `name` from ~/env/sensitive.sh,
  # unless the environment has it. Shells don't carry API keys, so each
  # wrapper below reads the one key its tool needs.
  exportSecret = name: ''
    ${import ./secret.nix { inherit config; }}
    if [ -z "''${${name}:-}" ]; then
      key=$(secret ${name})
      [ -z "$key" ] || export ${name}="$key"
    fi
  '';

  # agy uses the Gemini API when there is a Gemini key. Otherwise it uses
  # its default backend, which needs a Google sign-in. This `--settings`
  # replaces the package's `--settings`, so it includes the package's
  # settings. A `--settings` given on the command line replaces both.
  agySettings = builtins.toJSON (
    (antigravity-cli.settings or { }) // { modelProvider = "gemini"; }
  );
  agyWithKey = pkgs.writeShellApplication {
    name = "agy";
    text = ''
      ${exportSecret "GEMINI_API_KEY"}
      if [ -n "''${GEMINI_API_KEY:-}" ]; then
        set -- --settings ${lib.escapeShellArg agySettings} "$@"
      fi
      exec ${antigravity-cli}/bin/agy "$@"
    '';
  };

  gooseWithKey = pkgs.writeShellApplication {
    name = "goose";
    text = ''
      ${exportSecret "OPENROUTER_API_KEY"}
      exec ${goose}/bin/goose "$@"
    '';
  };
in
{
  imports = [
    ./core.nix
    ./paseo.nix
    ./confidential.nix
    ./pi-confidential.nix
  ];

  home.packages = [
    agyWithKey # Google Antigravity agent (see pkgs/antigravity-cli)
    claude-code
    rsync # Platform-aware wrapper (see pkgs/rsync.nix)
    pkgs.bat # Cat with syntax highlighting
    pkgs.gh # GitHub CLI
    pkgs.go
    gooseWithKey # Block's goose AI agent (see pkgs/goose)
    pkgs.nil # Nix LSP
    pkgs.nixfmt # Nix formatter
    pkgs.nodejs # Required by coc.nvim
    pkgs.python3
    pkgs.tmux
    pkgs.tree
    pkgs.uv # Python package manager
    pkgs.wget
    pkgs.yubikey-manager # ykman CLI
  ] ++ lib.optionals pkgs.stdenv.isLinux [
    # macOS ships these.
    pkgs.file
    pkgs.sqlite
  ];

  home.sessionVariables = {
    GOPATH = "$HOME/gocode";
    AIDER_ARCHITECT = "true";
    AIDER_AUTO_COMMITS = "false";
    AIDER_DARK_MODE = "true";
    AIDER_EDITOR_MODEL = "openrouter/anthropic/claude-3.5-sonnet";
    AIDER_MODEL = "openai/o1";
    AIDER_SHOW_MODEL_WARNINGS = "false";
    DOTFILES_NVIM_ENABLE_COC = "1";
  };

  home.sessionPath = [
    "$HOME/gocode/bin"
  ];

  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };
}
