# home-manager's installPackages step removes the old home-manager-path from
# the Nix profile and then installs the new home-manager-path. In between,
# ~/.nix-profile/bin is empty for about 0.1 s, and a script that starts a
# profile tool in that window fails with exit 127. Agents run `hms` several
# times a day, so a loop that runs a profile tool often fails often. For
# example, the render loop of lexe's `just markdown-watch` runs
# `sleep 0.25`, so the loop exits on about 40% of `hms` runs, and the
# preview stops updating.
#
# So this module replaces the step, installing the new home-manager-path
# first and removing the old home-manager-path after. The profile thus
# always holds a home-manager-path.
#
# With mkForce, upstream changes to the step don't take effect here. So on
# each home-manager bump, compare this step with installPackages in
# home-manager's modules/home-environment.nix.
{ config, lib, ... }:
let
  cfg = config.home;
in
{
  home.activation.installPackages = lib.mkForce (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      new=${cfg.path}
      if [[ ! -e ${cfg.profileDirectory}/manifest.json ]]; then
        # nix-env replaces the old package in the same generation.
        run nix-env -i "$new"
      else
        installed=$(nixProfileList home-manager-path)
        if ! grep -qxF "$new" <<< "$installed"; then
          # Two elements may hold the same file only at different
          # priorities.
          prio=$(nix profile list --json | jq '
            [.elements[]
              | select(any(.storePaths[]; endswith("home-manager-path")))
              | .priority]
            | if any(. == 5) then 4 else 5 end')
          run nix profile install --priority "$prio" "$new"
        fi

        for path in $(grep -vxF "$new" <<< "$installed" || true); do
          run nix profile remove "$path"
        done
      fi
    ''
  );
}
