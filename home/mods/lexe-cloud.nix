# lexe.cloud's CLI, `lexe-cloud`, and the skill for its browser steps
# (`lexe-cloud browser`), which drive the Brave in a lexe.cloud desktop.
# Both come from Lexe's public repo at one pinned revision, so the skill
# always describes the CLI installed. The CLI builds from source and
# rebuilds whenever the pin moves.
#
# The CLI's address, account and log policy are the human's to set: the
# skill says which variables hold them.
{ pkgs, sources, ... }:
let
  repo = sources.lexe-projects-public;
  lexe-cloud =
    pkgs.callPackage "${repo}/lexe-cloud/nix/pkgs/lexe-cloud-client" { };
  skill = "${repo}/skills/lexe-cloud-browser";
in
{
  home.packages = [ lexe-cloud ];

  home.file = {
    ".claude/skills/lexe-cloud-browser".source = skill;
    ".codex/skills/lexe-cloud-browser".source = skill;
  };
}
