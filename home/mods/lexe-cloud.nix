# lexe.cloud's CLI, `lexe-cloud`, and the skill for its browser steps
# (`lexe-cloud browser`), which drive the Brave in a lexe.cloud desktop.
# Both come from Lexe's public repo at one pinned revision, so the skill
# always describes the CLI installed. The CLI builds from source and
# rebuilds whenever the pin moves.
#
# The CLI reads three settings from the environment, set here for one
# environment of lexe.cloud: its address, the release log's policy, which
# is public and comes from the pin, and the path of a file holding the
# root secret of the account that agents use. The human makes that account
# and saves the file. Nothing here reads it, and no agent may.
{ config, lib, pkgs, sources, ... }:
let
  repo = sources.lexe-projects-public;
  lexe-cloud =
    pkgs.callPackage "${repo}/lexe-cloud/nix/pkgs/lexe-cloud-client" { };
  skill = "${repo}/skills/lexe-cloud-browser";

  # Only staging runs desktops today.
  env = "staging";
  url = "https://staging.lexe.cloud";
  # Relative to the home directory.
  dir = ".config/lexe-cloud/${env}";
  home = config.home.homeDirectory;
  settings = {
    LEXE_CLOUD_URL = url;
    LEXE_CLOUD_LOG_POLICY = "${home}/${dir}/log-policy.json";
    LEXE_CLOUD_ROOT_SECRET_FILE = "${home}/${dir}/root-secret";
  };
in
{
  home.packages = [ lexe-cloud ];

  home.file = {
    ".claude/skills/lexe-cloud-browser".source = skill;
    ".codex/skills/lexe-cloud-browser".source = skill;
    # At a path that stays the same when the pin moves, for the shells
    # that started before it did.
    "${dir}/log-policy.json".source =
      "${repo}/lexe-cloud/nix/hosts/${env}-log-policy.json";
  };

  home.sessionVariables = settings;
  # A Claude Code session gets them from here too: an agent's shell
  # inherits the session variables of the Paseo daemon that started it,
  # which are those of the daemon's start.
  claude.settings.env = settings;

  # Only the owner may read the root secret, or list its folder.
  home.activation.lexeCloudSecretPerms =
    lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      run chmod 700 "$HOME/${dir}"
      if [ -f "$HOME/${dir}/root-secret" ]; then
        run chmod 600 "$HOME/${dir}/root-secret"
      fi
    '';
}
