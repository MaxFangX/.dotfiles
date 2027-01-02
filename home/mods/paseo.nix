# Paseo. Imported by mods/dev.nix, so every dev machine gets:
#
#  1. Paseo from @maxfangx's fork releases (pkgs/paseo): the `paseo` CLI
#     and daemon everywhere, plus the desktop app on macOS, which lands in
#     ~/Applications/Home Manager Apps via targets.darwin.copyApps.
#
#  2. A `cross-env` shim for local Paseo *development* (only when a
#     checkout exists). Paseo's paseo.json setup/service commands invoke
#     a bare `cross-env`, which normally resolves from the repo's
#     node_modules/.bin. Our nix-managed PATH doesn't include that dir,
#     so those commands die with `command not found: cross-env`. We're on
#     a fork that continually rebases onto upstream, so we fix this in the
#     environment rather than editing the upstream-tracked paseo.json.
#
#  3. Daemon settings (`lexe.paseo.daemonConfig`), applied to
#     ~/.paseo/config.json at activation with `paseo daemon config set`
#     and reloaded live when a daemon is up. The daemon owns that file
#     (the settings UI writes it), so nix can't manage it as a whole;
#     setting individual paths through the CLI keeps both happy.
#     Defaults inject Paseo's agent tools, use Luna for metadata, and
#     add the worker profiles and the Codex lead compaction plugin.
#     Profiles (`agentProfiles`) and plugins (`plugins`) merge by ID.
#
# Plus one opt-in piece:
#
#  4. An always-on Paseo *daemon* (`lexe.paseo.enableService`).
#     Runs `paseo daemon run` from (1) as a systemd user service (Linux)
#     or launchd agent (macOS). Relay stays on by default so the daemon
#     is reachable from the phone/desktop app; pair it with
#     `paseo daemon pair`. Off by default so importing this module on a
#     dev laptop doesn't spin up a production daemon.
{
  config,
  lib,
  pkgs,
  paseo,
  ...
}:
let
  isLinux = pkgs.stdenv.hostPlatform.isLinux;
  isDarwin = pkgs.stdenv.hostPlatform.isDarwin;

  homeDir = config.home.homeDirectory;
  paseoRepo = "${homeDir}/dev/paseo";

  cfg = config.lexe.paseo;

  # Merge managed entries into the value at a config path with a jq filter
  # from `$old` and `$managed` to the new value. Only write when it differs.
  # Entries and fields that aren't managed stay as they are in the app.
  syncConfig = { name, path, managed, filter }: pkgs.writeShellApplication {
    name = "paseo-sync-${name}";
    runtimeInputs = [ paseo pkgs.jq ];
    text = ''
      home=$1
      new=$(paseo daemon config get --home "$home" ${path} |
        jq -c --argjson managed ${
          lib.escapeShellArg (builtins.toJSON managed)
        } '
          .value as $old | ${filter} | select(. != $old)
        ')
      if [[ -n "$new" ]]; then
        paseo daemon config set --home "$home" ${path} "$new" >/dev/null
      fi
    '';
  };

  # Drop retired profiles, then match the rest by ID, keeping the order
  # chosen in Paseo.
  syncProfiles = syncConfig {
    name = "profiles";
    path = "daemon.agentProfiles";
    managed = {
      profiles = cfg.agentProfiles;
      retired = cfg.retiredAgentProfiles;
    };
    filter = ''
      reduce $managed.profiles[] as $p (
        $old // [] | map(select(.id | IN($managed.retired[]) | not));
        (map(.id) | index($p.id)) as $i
        | if $i == null then . + [$p] else .[$i] += $p end)'';
  };

  syncPlugins = syncConfig {
    name = "plugins";
    path = "plugins";
    managed = cfg.plugins;
    filter = "($old // {}) * $managed";
  };

  crossEnv = pkgs.writeShellScriptBin "cross-env" ''
    # Delegate to the Paseo checkout's real cross-env. Prefer the repo
    # of the current working dir (e.g. a worktree under ~/.paseo) when
    # it has one, then fall back to the canonical checkout in ~/dev.
    for bin in \
      "$PWD/node_modules/.bin/cross-env" \
      "${paseoRepo}/node_modules/.bin/cross-env"; do
      if [ -x "$bin" ]; then
        exec "$bin" "$@"
      fi
    done
    echo "cross-env shim: no cross-env found in $PWD or ${paseoRepo}" >&2
    exit 127
  '';

  # The daemon launches agent CLIs (claude, codex, git, node, ...), so it
  # needs the same nix-managed PATH an interactive shell gets. systemd /
  # launchd start with a bare environment, so source home-manager's
  # session vars and prepend the profile bin before exec'ing the daemon.
  # Sourcing ~/env/sensitive.sh too would give every agent every secret.
  startScript = pkgs.writeShellScript "paseo-start" ''
    sessionVars="${config.home.profileDirectory}/etc/profile.d/hm-session-vars.sh"
    [ -f "$sessionVars" ] && . "$sessionVars"
    export PATH="${config.home.profileDirectory}/bin:$PATH"
    exec ${paseo}/bin/paseo daemon run --home "${homeDir}/.paseo"
  '';
in
{
  options.lexe.paseo.enableService = lib.mkEnableOption ''
    an always-on Paseo daemon (systemd user service / launchd agent)
    running the fork's `paseo daemon run`'';

  options.lexe.paseo.daemonConfig = lib.mkOption {
    type = lib.types.attrsOf (pkgs.formats.json { }).type;
    default = { };
    description = ''
      Paseo daemon settings by dotted config path (see `paseo daemon
      config get`), applied to ~/.paseo/config.json at activation.
    '';
    example = { "daemon.mcp.injectIntoAgents" = true; };
  };

  options.lexe.paseo.agentProfiles = lib.mkOption {
    type = lib.types.listOf (lib.types.attrsOf (pkgs.formats.json { }).type);
    default = [ ];
    description = ''
      Named profiles to merge by ID on activation. Set only non-secret
      fields. Removing a profile here leaves the local copy in Paseo, unless
      its ID is added to `retiredAgentProfiles`.
    '';
  };

  options.lexe.paseo.retiredAgentProfiles = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "IDs of old profiles to delete from Paseo on activation.";
  };

  options.lexe.paseo.plugins = lib.mkOption {
    type = lib.types.attrsOf (pkgs.formats.json { }).type;
    default = { };
    description = ''
      Plugin registrations to merge by ID on activation. Setting any also
      turns plugins on. Removing one here leaves it registered in Paseo.
    '';
    example = {
      my-plugin = { source = "directory"; path = "/abs/dir"; enabled = true; };
    };
  };

  config = lib.mkMerge [
    (lib.mkIf (cfg.plugins != { }) {
      lexe.paseo.daemonConfig.pluginsEnabled = lib.mkDefault true;
      home.activation.paseoPlugins =
        lib.hm.dag.entryAfter [ "paseoDaemonConfig" ] ''
          run ${lib.getExe syncPlugins} "${homeDir}/.paseo"
        '';
    })

    (lib.mkIf (cfg.agentProfiles != [ ]) {
      assertions = [
        {
          assertion = lib.allUnique (map (p: p.id) cfg.agentProfiles);
          message = "Paseo profile IDs must be unique.";
        }
        {
          assertion = !(cfg.daemonConfig ? "daemon.agentProfiles");
          message = "Use lexe.paseo.agentProfiles for Paseo profiles.";
        }
      ];
      home.activation.paseoAgentProfiles =
        lib.hm.dag.entryAfter [ "paseoDaemonConfig" ] ''
          run ${lib.getExe syncProfiles} "${homeDir}/.paseo"
        '';
    })

    # (1) Paseo and (2) the dev shim when a checkout is present.
    {
      home.packages = [ paseo ]
        ++ lib.optional (builtins.pathExists paseoRepo) crossEnv;
    }

    # (3) Daemon settings. `config set` saves, then reloads the running
    # daemon when there is one, so this is safe with the daemon up or down.
    {
      lexe.paseo.daemonConfig = {
        "daemon.mcp.injectIntoAgents" = lib.mkDefault true;
        # The fork skips Luna for confidential content (confidential.nix).
        "agents.metadataGeneration.providers" = lib.mkDefault [
          { provider = "codex"; model = "gpt-6-luna"; }
        ];
      };

      # Several profiles can fill one role. `agent-limits` says whether a new
      # worker starts on Opus or Astra (see ai/AGENTS.md). A host's own module
      # can add more profiles.
      lexe.paseo.agentProfiles =
        let
          opus = {
            color = "orange";
            provider = "claude";
            model = "claude-opus-5-6";
            modeId = "bypassPermissions";
          };
          astra = {
            provider = "codex";
            model = "gpt-6.3-astra";
            modeId = "full-access";
          };
        in
        [
          (opus // {
            id = "claude-opus-standard";
            name = "Opus 5.6 medium";
            thinkingOptionId = "medium";
            notes = "Standard worker and standard reviewer, for most tasks. "
              + "Start one only when `agent-limits` says Opus.";
          })
          (opus // {
            id = "claude-opus-premium";
            name = "Opus 5.6 high";
            thinkingOptionId = "high";
            notes = "Premium worker and premium reviewer, for more complex "
              + "and difficult tasks. Start one only when `agent-limits` "
              + "says Opus.";
          })
          (opus // {
            id = "claude-opus-exceptional";
            name = "Opus 5.6 xhigh";
            thinkingOptionId = "xhigh";
            notes = "Exceptional worker, only for exceptionally difficult "
              + "challenges. Start one only when `agent-limits` says Opus. "
              + "Otherwise use the premium Astra profile.";
          })
          (astra // {
            id = "codex-astra-standard";
            name = "Astra 6.3 high";
            color = "indigo";
            thinkingOptionId = "high";
            notes = "Standard worker and standard reviewer, for most tasks, "
              + "when `agent-limits` says Astra.";
          })
          (astra // {
            id = "codex-astra-premium";
            name = "Astra 6.3 xhigh";
            color = "sky";
            thinkingOptionId = "xhigh";
            notes = "Premium worker and premium reviewer, for more complex "
              + "and difficult tasks, when `agent-limits` says Astra. Also "
              + "the orchestrator on Codex.";
          })
        ];
      lexe.paseo.retiredAgentProfiles = [
        "codex-astra-orchestrator"
        "codex-astra-premium-worker"
        "codex-sol-worker"
      ];

      # Compact interactive Codex agents at 220K tokens. Paseo runs the plugin
      # from this checkout.
      lexe.paseo.plugins.codex-lead-compaction = {
        source = "directory";
        path = "${homeDir}/.dotfiles/paseo/codex-lead-compaction";
        enabled = true;
      };

      home.activation.paseoDaemonConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] (
        lib.concatStringsSep "\n" (lib.mapAttrsToList (path: value: ''
          ${paseo}/bin/paseo daemon config set --home "${homeDir}/.paseo" \
            ${lib.escapeShellArg path} ${lib.escapeShellArg (builtins.toJSON value)} \
            >/dev/null || echo "paseo daemon config set ${path} failed" >&2
        '') cfg.daemonConfig)
      );
    }

    # (4) Always-on daemon — opt-in per host.
    (lib.mkIf cfg.enableService {
      # Enable "linger" so the systemd user instance (and thus this
      # service) starts at boot, not just on login.
      home.activation.enablePaseoLinger = lib.mkIf isLinux (
        lib.hm.dag.entryAfter [ "reloadSystemd" ] ''
          ${pkgs.systemd}/bin/loginctl enable-linger \
            --no-ask-password "$USER" 2>/dev/null || true
        ''
      );

      # Linux — systemd user service
      systemd.user.services.paseo = lib.mkIf isLinux {
        Install.WantedBy = [ "default.target" ];

        Unit = {
          Description = "Paseo Daemon";
          After = [ "network.target" ];
        };

        Service = {
          Type = "simple";
          ExecStart = toString startScript;
          Restart = "on-failure";
          RestartSec = 5;
          # Every agent and its builds run in this unit. If the kernel kills
          # one of them for memory, keep the rest running.
          OOMPolicy = "continue";
          WorkingDirectory = homeDir;
        };
      };

      # macOS — launchd agent
      launchd.agents.paseo = lib.mkIf isDarwin {
        enable = true;
        config = {
          ProcessType = "Background";
          ProgramArguments = [ (toString startScript) ];
          WorkingDirectory = homeDir;
          RunAtLoad = true;
          KeepAlive = {
            SuccessfulExit = false;
            Crashed = true;
          };
          ThrottleInterval = 5;
        };
      };
    })
  ];
}
