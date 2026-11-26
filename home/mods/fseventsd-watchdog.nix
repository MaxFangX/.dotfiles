# macOS: a root LaunchDaemon that restarts fseventsd when it leaks (see
# fseventsd-watchdog.sh). Home Manager can't write /Library/LaunchDaemons,
# so `fseventsd-watchdog-install` copies the daemon there with sudo, and
# activation warns while the installed copy differs from this one.
{ lib, pkgs, ... }:
let
  label = "ng.maxfa.fseventsd-watchdog";
  dest = "/Library/LaunchDaemons/${label}.plist";
  log = "/var/log/fseventsd-watchdog.log";

  # The script sits inline in the plist, which is root's to change: a
  # separate file would also need a root-owned home, and one in the Nix
  # store could be garbage-collected.
  plist = pkgs.writeText "${label}.plist" (
    lib.generators.toPlist { escape = true; } {
      Label = label;
      ProgramArguments = [
        "/bin/sh"
        "-c"
        (builtins.readFile ./fseventsd-watchdog.sh)
      ];
      StartInterval = 600;
      StandardOutPath = log;
      StandardErrorPath = log;
    }
  );

  install = pkgs.writeShellScriptBin "fseventsd-watchdog-install" ''
    set -euo pipefail
    sudo install -o root -g wheel -m 644 ${plist} ${dest}
    sudo launchctl bootout system/${label} 2>/dev/null || true
    sudo launchctl bootstrap system ${dest}
    echo "Installed ${dest}; it logs to ${log}"
  '';
in
{
  home.packages = [ install ];

  home.activation.checkFseventsdWatchdog =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if ! cmp -s ${plist} ${dest}; then
        warnEcho "${dest} is missing or stale; run: fseventsd-watchdog-install"
      fi
    '';
}
