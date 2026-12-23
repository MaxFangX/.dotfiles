# Codex settings, merged into ~/.codex/config.toml.
#
# Codex writes config.toml itself (trusted projects, notices), so
# home-manager can't own it. Instead modules set `codex.settings`, and its
# keys are merged in on activation, as claude-settings.nix does for Claude
# Code, leaving the rest of the file alone. A key removed here stays in the
# file until removed by hand.
#
# Hooks go under `codex.settings.hooks.<Event>`, in the format of Claude
# Code's hook groups. Codex skips a hook until config.toml records the hook's
# hash as trusted, which `/hooks` in Codex does after a review. The hooks
# set here are reviewed as commits, so activation records their hashes.
{ config, lib, pkgs, codex, ... }:
let
  cfg = config.codex.settings;
  python = pkgs.python3.withPackages (p: [ p.tomli-w ]);

  # Merge the settings into config.toml, then mark their hooks trusted. A
  # table merges key by key, and any other value replaces the file's.
  merge = pkgs.writeText "codex-settings-merge.py" ''
    import copy, json, os, subprocess, sys, tempfile, threading, tomllib
    import tomli_w

    def merge(dst, src):
        for k, v in src.items():
            if isinstance(v, dict) and isinstance(dst.get(k), dict):
                merge(dst[k], v)
            else:
                dst[k] = v

    def write(path, doc):
        # Codex may be reading the file, so write a temp file and rename it.
        fd, tmp = tempfile.mkstemp(dir=os.path.dirname(path))
        with os.fdopen(fd, "wb") as f:
            tomli_w.dump(doc, f)
        os.replace(tmp, path)

    def list_hooks(codex):
        # The hooks Codex finds from the home directory, by its app server.
        client = {"name": "home-manager", "version": "0"}
        requests = [
            {"id": 1, "method": "initialize", "params": {"clientInfo": client}},
            {"method": "initialized"},
            {"id": 2, "method": "hooks/list",
             "params": {"cwds": [os.path.expanduser("~")]}},
        ]
        server = subprocess.Popen(
            [codex, "app-server"], stdin=subprocess.PIPE,
            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
        timer = threading.Timer(30, server.kill)
        timer.start()
        try:
            for request in requests:
                server.stdin.write(json.dumps(request) + "\n")
            server.stdin.flush()
            for line in server.stdout:
                reply = json.loads(line)
                if reply.get("id") == 2:
                    return reply["result"]["data"][0]["hooks"]
            raise RuntimeError("no answer to hooks/list")
        finally:
            timer.cancel()
            server.kill()

    def untrusted(path, events, hooks):
        # The state that marks as trusted each hook of `events` in the file.
        events = {e.lower() for e in events}
        return {
            h["key"]: {"trusted_hash": h["currentHash"]}
            for h in hooks
            if h["sourcePath"] == path and h["eventName"].lower() in events
            and h["trustStatus"] != "trusted"
        }

    path, codex = os.path.realpath(sys.argv[1]), sys.argv[2]
    settings = json.loads(sys.argv[3])
    try:
        with open(path, "rb") as f:
            doc = tomllib.load(f)
    except FileNotFoundError:
        doc = {}
    old = copy.deepcopy(doc)
    merge(doc, settings)
    if doc != old:
        write(path, doc)

    # Codex computes a hook's hash, and may compute it differently after an
    # update, so ask every time.
    events = [e for e in settings.get("hooks", {}) if e != "state"]
    if events:
        try:
            state = untrusted(path, events, list_hooks(codex))
        except Exception as e:
            print(f"codex.settings: hooks not trusted: {e!r}", file=sys.stderr)
            state = {}
        if state:
            merge(doc, {"hooks": {"state": state}})
            write(path, doc)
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
        ${codex}/bin/codex ${lib.escapeShellArg (builtins.toJSON cfg)}
    ''
  );
}
