# Not a module, but shell text for a wrapper script. The text creates
# `$dir`, a directory in RAM that only this user can reach, and defines
# `drop`, which deletes it, and `drop_on_exit`. The script needs
# coreutils in its PATH.
{ config, pkgs }:
name:
let
  parent = "${config.home.homeDirectory}/.local/state/${name}";

  create =
    if pkgs.stdenv.hostPlatform.isDarwin then ''
      # RAM disk pages are allocated as written, so the size is only a cap.
      dev=$(/usr/sbin/diskutil image attach --noMount ram://4G)
      /sbin/newfs_hfs "$dev" > /dev/null
      install -d -m 700 "${parent}"
      dir=$(mktemp -d "${parent}/ram.XXXXXX")
      /usr/sbin/diskutil mount -mountOptions nobrowse -mountPoint "$dir" \
        "$dev" > /dev/null
      drop() {
        /usr/sbin/diskutil unmountDisk force "$dev"
        /usr/sbin/diskutil eject "$dev"
        rmdir "$dir"
      }
    '' else ''
      : "''${XDG_RUNTIME_DIR:?not set, so there is no tmpfs for the state}"
      dir=$(mktemp -d "$XDG_RUNTIME_DIR/${name}.XXXXXX")
      drop() { rm -rf "$dir"; }
    '';
in
''
  ${create}
  # Once the wrapper's program exits, runs the given command, if any,
  # then drops `$dir`.
  drop_on_exit() {
    # The wrapper `exec`s its program, which keeps this PID.
    local pid=$$
    # Double-forked out of the program's process tree, which Paseo kills.
    ( (
      # A failed step must not stop the rest.
      set +e
      trap "" HUP INT TERM
      while kill -0 "$pid" 2> /dev/null; do sleep 1; done
      "$@"
      drop
    ) < /dev/null > /dev/null 2>&1 & )
  }
''
