# Codex settings, merged into ~/.codex/config.toml.
#
# Codex writes config.toml itself (trusted projects, notices), so
# home-manager can't own it. Instead modules set `codex.settings`, and its
# keys are merged in on activation, as claude-settings.nix does for Claude
# Code, leaving the rest of the file alone. A key removed here stays in the
# file until removed by hand.
{ config, lib, pkgs, ... }:
let
  cfg = config.codex.settings;
  python = pkgs.python3.withPackages (p: [ p.tomli-w ]);

  # Merge the settings into config.toml. A table merges key by key, and any
  # other value replaces the file's.
  merge = pkgs.writeText "codex-settings-merge.py" ''
    import copy, json, os, sys, tempfile, tomllib, tomli_w

    def merge(dst, src):
        for k, v in src.items():
            if isinstance(v, dict) and isinstance(dst.get(k), dict):
                merge(dst[k], v)
            else:
                dst[k] = v

    path, settings = sys.argv[1], json.loads(sys.argv[2])
    try:
        with open(path, "rb") as f:
            doc = tomllib.load(f)
    except FileNotFoundError:
        doc = {}
    old = copy.deepcopy(doc)
    merge(doc, settings)
    if doc == old:
        sys.exit()

    # Codex may be reading the file, so write a temp file and rename it.
    fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
    with os.fdopen(fd, "wb") as f:
        tomli_w.dump(doc, f)
    os.replace(tmp, path)
  '';
in
{
  options.codex.settings = lib.mkOption {
    # Merges nested keys, so two modules can each set some of a table.
    type = lib.types.attrsOf lib.types.anything;
    default = { };
    description = "Keys merged into ~/.codex/config.toml on activation.";
    example = { model_auto_compact_token_limit = 187000; };
  };

  config.home.activation.codexSettings = lib.mkIf (cfg != { }) (
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      mkdir -p "$HOME/.codex"
      run ${python}/bin/python3 -I ${merge} "$HOME/.codex/config.toml" \
        ${lib.escapeShellArg (builtins.toJSON cfg)}
    ''
  );
}
