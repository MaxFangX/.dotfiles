# lexe.cloud's CLI, `lexe-cloud`, and the skill for its browser steps
# (`lexe-cloud browser`), which drive the Brave in a lexe.cloud desktop.
# Both come from Lexe's public repo at one pinned revision, so the skill
# always describes the CLI installed. The CLI builds from source and
# rebuilds whenever the pin moves.
#
# The CLI's one setting here is lexe.cloud's address. The release log's
# policy for that address is built into the CLI. The root secret of the
# account that agents use is in `~/.config/lexe-cloud/<host>/root-secret`,
# where the human's `lexe-cloud login` keeps it. Nothing here reads it,
# and no agent may.
{ config, lib, pkgs, sources, ... }:
let
  repo = sources.lexe-projects-public;
  lexe-cloud =
    pkgs.callPackage "${repo}/lexe-cloud/nix/pkgs/lexe-cloud-client" { };
  skill = "${repo}/skills/lexe-browser";

  # Staging. The CLI's own default is prod, `app.lexe.cloud`.
  host = "staging.lexe.cloud";
  settings.LEXE_CLOUD_URL = "https://${host}";

  # Where the policy and the root secret were before `login`, relative to
  # the home directory.
  oldDir = ".config/lexe-cloud/staging";
in
{
  home.packages = [ lexe-cloud ];

  # `lexe-cloud skill install` can't write here: these are links into the
  # store.
  home.file = {
    ".claude/skills/lexe-browser".source = skill;
    ".codex/skills/lexe-browser".source = skill;
  };

  home.sessionVariables = settings;
  # A Claude Code session gets it from here too: an agent's shell
  # inherits the session variables of the Paseo daemon that started it,
  # which are those of the daemon's start.
  claude.settings.env = settings;

  # A session started before 2026-12-12 still names the policy and the
  # root secret in the old folder, and the CLI reads the files it names.
  # So both stay there until those sessions are gone: the policy, and a
  # link to where `login` keeps the root secret.
  home.file."${oldDir}/log-policy.json".source =
    "${repo}/lexe-cloud/nix/hosts/staging-log-policy.json";
  home.activation.lexeCloudOldSecretPath =
    lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      old="$HOME/${oldDir}/root-secret"
      if [ ! -e "$old" ] && [ ! -L "$old" ]; then
        run ln -s "../${host}/root-secret" "$old"
      fi
    '';
}
