# Confidential inference for Pi (pi.dev): Kimi K3.1 Pro and DeepSeek
# V4.1 Flash 1214, served inside Tinfoil's enclaves behind the local
# attestation-verifying proxy (tinfoil.nix). Pi speaks OpenAI Chat
# Completions, so it talks to the proxy directly, without the router that
# Claude Code needs (confidential.nix).
#
# Three commands wrap `pi`, which is not in PATH by itself. Each gives Pi
# its own agent directory in place of ~/.pi/agent, with the proxy as the
# only provider, and turns off Pi's version check and model catalog
# fetch, so the proxy is a session's only outbound connection. Each also
# loads pi-permissions.ts, so Pi asks before a tool call that can change
# something.
#
#  - `kimi-confidential` keeps the directory on disk, so its sessions
#    can be resumed. Pi never deletes a transcript, so each start
#    deletes those not written to for 30 days. Paseo has it as the
#    provider `pi-confidential`, with a profile.
#  - `kimi-incognito` keeps the directory and temp files in RAM, and
#    drops them when Pi exits.
#  - `deepseek-incognito` is `kimi-incognito` on DeepSeek.
#
# All three need TINFOIL_API_KEY in ~/env/sensitive.sh.
{
  config,
  lib,
  pkgs,
  paseo,
  pi,
  ...
}:
let
  envFile = "${config.home.homeDirectory}/env/sensitive.sh";
  secretFn = import ./secret.nix { inherit config; };
  ramDir = import ./ram-dir.nix { inherit config pkgs; };
  stateDir = "${config.home.homeDirectory}/.local/state/kimi-confidential";

  provider = "tinfoil";
  model = "kimi-k3-1-pro";
  # Tinfoil's `deepseek-v4-1-flash` is the older 1017 build.
  deepseekModel = "deepseek-v4-1-flash-1214";

  # Pi's catalog has these models only on their makers' APIs, so the
  # entries are repeated here, with Tinfoil's prices in USD per 1M tokens.
  models.providers.${provider} = {
    name = "Tinfoil";
    baseUrl = "http://127.0.0.1:3301/v1";
    api = "openai-completions";
    apiKey = "$TINFOIL_API_KEY";
    models = [
      {
        id = model;
        name = "Kimi K3.1 Pro";
        reasoning = true;
        input = [ "text" "image" ];
        cost = { input = 4; output = 20; cacheRead = 0.4; cacheWrite = 0; };
        contextWindow = 1048576;
        maxTokens = 131072;
        # The model reasons at three efforts and can't turn reasoning off.
        thinkingLevelMap = {
          off = null;
          minimal = null;
          low = "low";
          medium = null;
          high = "high";
          xhigh = null;
          max = "max";
        };
        compat = {
          supportsStore = false;
          supportsReasoningEffort = true;
          maxTokensField = "max_tokens";
          supportsStrictMode = false;
          thinkingFormat = "openai";
          requiresReasoningContentOnAssistantMessages = true;
        };
      }
      {
        id = deepseekModel;
        name = "DeepSeek V4.1 Flash 1214";
        reasoning = true;
        input = [ "text" "image" ];
        cost = {
          input = 0.6;
          output = 1.45;
          cacheRead = 0.01;
          cacheWrite = 0;
        };
        contextWindow = 1048576;
        maxTokens = 131072;
        thinkingLevelMap = {
          off = "none";
          minimal = null;
          low = "low";
          medium = null;
          high = "high";
          xhigh = "xhigh";
          max = "max";
        };
        compat = {
          supportsStore = false;
          supportsReasoningEffort = true;
          maxTokensField = "max_tokens";
          supportsStrictMode = false;
          thinkingFormat = "openai";
        };
      }
    ];
  };

  settings = {
    defaultProvider = provider;
    defaultModel = model;
    defaultThinkingLevel = "high";
    # Enclave tokens cost several times commodity hosting and a turn pays
    # for its whole context, so compact at half of the 1M window.
    compaction.modelOverrides = lib.genAttrs
      (map (id: "${provider}/${id}") [ model deepseekModel ])
      (_: { reserveTokens = 524288; });
    extensions = [ "${./pi-permissions.ts}" ];
  };

  json = name: value: pkgs.writeText name (builtins.toJSON value);
  modelsFile = json "pi-confidential-models.json" models;
  settingsFile = json "pi-confidential-settings.json" settings;

  # `setup` is shell text that sets `$agent` to Pi's agent directory,
  # which must exist and be private to this user.
  mkWrapper = name: setup: pkgs.writeShellApplication {
    inherit name;
    runtimeInputs = with pkgs; [
      coreutils
      findutils
      jq
      pi
    ];
    text = ''
      ${secretFn}
      if [ -z "''${TINFOIL_API_KEY:-}" ]; then
        TINFOIL_API_KEY=$(secret TINFOIL_API_KEY)
      fi
      : "''${TINFOIL_API_KEY:?not set in ${envFile}}"
      export TINFOIL_API_KEY

      ${setup}

      # Paseo starts several wrappers at once, so each step below is safe
      # to run concurrently.

      # Replacing a link leaves a moment with none, so only a link that
      # differs is replaced.
      link() {
        [ "$(readlink "$2" 2> /dev/null)" = "$1" ] || ln -sfn "$1" "$2"
      }
      link ${modelsFile} "$agent/models.json"
      # The global instructions, as Claude Code and Codex get them.
      link ${../../ai/AGENTS.md} "$agent/AGENTS.md"

      # Merges Nix's settings over Pi's own. Writes the file only when it
      # would change, so a start rarely overwrites a change Pi is making.
      settings="$agent/settings.json"
      [ -e "$settings" ] || touch "$settings"
      new=$(mktemp "$settings.XXXXXX")
      jq -s 'reduce .[] as $s ({}; . * $s)' "$settings" ${settingsFile} \
        > "$new"
      if cmp -s "$new" "$settings"; then
        rm "$new"
      else
        mv "$new" "$settings"
      fi

      export PI_CODING_AGENT_DIR="$agent"
      export PI_OFFLINE=1
      exec pi "$@"
    '';
  };

  confidential = mkWrapper "kimi-confidential" ''
    agent="${stateDir}"
    install -d -m 700 "$agent"
    # `-mtime +30` would keep a transcript for up to 31 days, so the age
    # is 30 days in minutes. Another start may delete the same files
    # first, so failures are ignored.
    if [ -d "$agent/sessions" ]; then
      find "$agent/sessions" -type f -mmin +43200 -delete || true
      find "$agent/sessions" -mindepth 1 -type d -empty -delete || true
    fi
  '';

  mkIncognito = name: extraSetup: mkWrapper name ''
    ${ramDir name}
    drop_on_exit
    agent="$dir/agent"
    install -d -m 700 "$agent" "$dir/tmp"
    export TMPDIR="$dir/tmp"
    ${extraSetup}
  '';

  incognito = mkIncognito "kimi-incognito" "";
  deepseekIncognito = mkIncognito "deepseek-incognito" ''
    set -- --model ${provider}/${deepseekModel} "$@"
  '';

  paseoProvider = {
    extends = "pi";
    label = "Pi (confidential)";
    description = "Pi on Kimi K3.1 Pro inside a Tinfoil enclave";
    # The Paseo fork generates names and commit text from this provider's
    # content only with marked providers (confidential.nix).
    confidential = true;
    # Paseo resolves a provider's command without the daemon's PATH, so
    # it gets the wrapper's profile path.
    command = [ "${config.home.profileDirectory}/bin/${confidential.name}" ];
    # Where Paseo itself looks for the sessions.
    env.PI_CODING_AGENT_DIR = stateDir;
  };
  paseoProfile = {
    id = "kimi-confidential";
    name = "Kimi K3.1 Pro (Tinfoil)";
    color = "violet";
    provider = "pi-confidential";
    model = "${provider}/${model}";
    thinkingOptionId = "high";
  };

  shellJson = value: lib.escapeShellArg (builtins.toJSON value);

  # Writes the provider into ~/.paseo/config.json, and the profile only
  # if it is absent, so the app's changes to the profile stay.
  sync = pkgs.writeShellApplication {
    name = "pi-confidential-sync";
    runtimeInputs = with pkgs; [
      coreutils
      jq
    ];
    text = ''
      ${secretFn}
      if [ -z "$(secret TINFOIL_API_KEY)" ]; then
        echo "pi-confidential-sync: no TINFOIL_API_KEY in ${envFile}; skipping"
        exit 0
      fi

      paseo_home="''${PASEO_HOME:-$HOME/.paseo}"
      paseo_cfg="$paseo_home/config.json"
      mkdir -p "$paseo_home"
      [ -s "$paseo_cfg" ] || echo '{ "version": 1 }' > "$paseo_cfg"

      tmp=$(mktemp)
      jq --indent 2 --argjson provider ${shellJson paseoProvider} \
        --argjson profile ${shellJson paseoProfile} '
        .agents.providers[$profile.provider] = $provider
        | if any(.daemon.agentProfiles[]?; .id == $profile.id) then .
          else .daemon.agentProfiles += [$profile] end
      ' "$paseo_cfg" > "$tmp"
      mv "$tmp" "$paseo_cfg"

      # Pick up the changes if a daemon is running.
      timeout 10 ${paseo}/bin/paseo reload > /dev/null 2>&1 || true
    '';
  };
in
{
  imports = [ ./tinfoil.nix ];

  home.packages = [ confidential incognito deepseekIncognito ];

  # The provider names the wrapper's profile path, so this runs once the
  # packages are installed.
  home.activation.piConfidentialSync =
    lib.hm.dag.entryAfter [ "installPackages" ] ''
      run ${lib.getExe sync}
    '';
}
