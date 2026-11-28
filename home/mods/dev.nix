# General dev tooling — LSP, formatters, direnv.
# Not suitable for security-critical machines.
{
  config,
  pkgs,
  antigravity-cli,
  claude-code,
  goose,
  rsync,
  ...
}:
let
  # goose takes its OpenRouter key from the environment, which shells
  # don't carry, so it reads that one key itself.
  gooseWithKey = pkgs.writeShellApplication {
    name = "goose";
    text = ''
      ${import ./secret.nix { inherit config; }}
      if [ -z "''${OPENROUTER_API_KEY:-}" ]; then
        key=$(secret OPENROUTER_API_KEY)
        [ -z "$key" ] || export OPENROUTER_API_KEY="$key"
      fi
      exec ${goose}/bin/goose "$@"
    '';
  };
in
{
  imports = [
    ./core.nix
    ./paseo.nix
    ./confidential.nix
    ./lspmux.nix
  ];

  home.packages = [
    antigravity-cli # Google Antigravity agent, `agy`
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
