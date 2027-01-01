# Shared config across all machines.
{
  config, lib, pkgs, sources, agent-hooks, agent-limits, codex, complain,
  git-hunk, jj, jj-hunk-tool, macctl, vgit-nvim, ...
}:
let
  # Agent skills in ai/skills/. Some are vendored copies: skills written by me
  # but managed in the lexe repo, and Paseo's own agent skills from the fork
  # checkout. Keep them in sync with `just skills-diff <peer>` /
  # `just skills-sync <peer> from|to` (see just/skill-sync.sh).
  sharedSkillNames = [
    "aeo"
    "codex-review"
    "complain"
    "jj"
    "jj-cleanup"
    "jj-rebase"
    "knowledge-doc"
    "lexe-way"
    "macctl"
    "mcp-cli"
    "orchestrate"
    "paseo"
    "paseo-handoff"
    "paseo-orchestrate"
    "product-design"
    "q"
    "rebase-review"
    "skill-sync"
    "standards-writing"
    "temp-worktree"
    "tighten"
    "tighten-code"
    "tighten-comments"
    "tighten-prose"
  ];

  # Keep the shared skill in sync with Lexe. Add Codex guidance at build time.
  codexOrchestrate =
    let
      skill = builtins.readFile ../../ai/skills/orchestrate/SKILL.md;
      guidance = builtins.readFile ../../ai/codex/orchestrate.md;
      heading = "## The team";
      parts = lib.splitString heading skill;
    in
    assert builtins.length parts == 2;
    pkgs.writeTextDir "SKILL.md"
      (lib.concatStringsSep "${guidance}\n${heading}" parts);

  sharedSkillFiles = lib.listToAttrs (lib.concatMap (name: [
    {
      name = ".claude/skills/${name}";
      value.source = ../../ai/skills + "/${name}";
    }
    {
      name = ".codex/skills/${name}";
      value.source =
        if name == "orchestrate" then codexOrchestrate
        else ../../ai/skills + "/${name}";
    }
  ]) sharedSkillNames);

  # Third-party skills, pinned with npins rather than vendored.
  securityAuditSkill =
    "${sources.security-audit-skill}/skills/security-audit";
  socraticTutorSkill =
    "${sources.janestreet-agent-skills}/socratic-tutor";
in
{
  imports = [
    ./claude-settings.nix
    ./codex-settings.nix
    ./git.nix
    ./install-packages.nix # Keeps ~/.nix-profile/bin full during `hms`
    ./jj.nix
  ];

  home.packages = [
    pkgs.coreutils # GNU coreutils (shadows BSD versions on macOS)
    pkgs.delta
    pkgs.fd
    pkgs.gnumake # Required by telescope-fzf-native.nvim
    pkgs.gnused # GNU sed (shadows BSD sed)
    pkgs.htop
    pkgs.jq
    pkgs.just
    pkgs.neovim
    pkgs.ripgrep
    pkgs.rustup
    pkgs.visidata # Terminal CSV/TSV viewer (`vd file.tsv`)
    pkgs.zsh
    agent-hooks
    agent-limits
    codex
    complain
    git-hunk
    jj-hunk-tool
    macctl

    # Installed as a package so it's always in PATH,
    # even when hm-session-vars.sh is skipped.
    (pkgs.writeShellScriptBin "hms"
      (builtins.readFile ../../bin/hms))
  ];

  home.sessionVariables = {
    EDITOR = "nvim";
    MANPAGER = "nvim +Man!";
    BAT_THEME = "gruvbox-dark";
    HOMEBREW_AUTO_UPDATE_SECS = "604800"; # 1 week
  };

  programs.bash = {
    enable = true;
    historyControl = [ "ignoreboth" ];
    historySize = 1000;
    historyFileSize = 2000;
    enableCompletion = true;
    initExtra = builtins.readFile ../../shell/bashrc-interactive.sh;
  };

  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
    enableBashIntegration = true;
    defaultCommand = builtins.concatStringsSep " " [
      "rg --files --fixed-strings --ignore-case"
      "--no-ignore --hidden --follow"
      "--glob '!*.git/*' --glob '!*target/*'"
    ];
    defaultOptions = [
      "--bind" "alt-a:select-all"
    ];
  };

  home.sessionPath = [
    "$HOME/.dotfiles/bin"
    "$HOME/.cargo/bin"
    "$HOME/.local/bin"
  ];

  home.sessionVariables.MANPATH =
    "/usr/share/man:$HOME/.local/share/man:$MANPATH";

  home.file = {
    ".zshrc".source = ../../zshrc;
    ".tmux.conf".source = ../../tmux.conf;
    # Stops macOS's login(1) printing "Last login: ..." in each new shell.
    ".hushlogin" = lib.mkIf pkgs.stdenv.isDarwin { text = ""; };
    ".zprofile" = lib.mkIf pkgs.stdenv.isDarwin { source = ../../zprofile; };
    ".config/nvim".source = ../../nvim;
    # The pinned vgit.nvim fork, loaded by nvim/lua/plugins/vgit.lua as a
    # local lazy.nvim plugin on hosts without a ~/dev/nvim/vgit.nvim
    # checkout (nvim's stdpath('data') is ~/.local/share/nvim).
    ".local/share/nvim/vgit.nvim".source = vgit-nvim;
    # Global justfile: machine-wide recipes via `just -g <recipe>`. just resolves
    # `mod` paths relative to the deployed justfile, so link the just/ tree next
    # to it so the worktree/workspace modules (and their scripts) resolve.
    ".config/just/justfile".source = ../../global.justfile;
    ".config/just/just".source = ../../just;
    ".dotfiles/zsh/plugins/fzf-tab".source = sources.fzf-tab;
    ".cargo/config.toml".text = lib.concatStrings [
      ''
        # Include links to definitions when viewing source in generated docs
        # rustdocflags = ["-Z", "unstable-options", "--generate-link-to-definition"]
      ''
      (lib.optionalString pkgs.stdenv.isDarwin ''

        # SGX cross-compilation (requires materializeinc/crosstools)
        [target.x86_64-fortanix-unknown-sgx]
        linker = "x86_64-unknown-linux-gnu-ld"
        # runner = "ftxsgx-runner-cargo"
      '')
    ];
    # Global instructions. Claude Code reads CLAUDE.md, which imports
    # AGENTS.md. Codex reads only AGENTS.md, so its copy includes CODEX.md.
    ".claude/AGENTS.md".source = ../../ai/AGENTS.md;
    ".claude/CLAUDE.md".source = ../../ai/CLAUDE.md;
    ".codex/AGENTS.md".text =
      lib.concatMapStringsSep "\n" builtins.readFile [
        ../../ai/AGENTS.md
        ../../ai/CODEX.md
      ];
    ".claude/skills/git-hunk/SKILL.md".source =
      "${git-hunk}/share/git-hunk/SKILL.md";
    ".codex/skills/git-hunk/SKILL.md".source =
      "${git-hunk}/share/git-hunk/SKILL.md";
    ".claude/skills/security-audit".source = securityAuditSkill;
    ".codex/skills/security-audit".source = securityAuditSkill;
    ".claude/skills/socratic-tutor".source = socraticTutorSkill;
    ".codex/skills/socratic-tutor".source = socraticTutorSkill;
    # TODO(max): Let Claude Code manage settings.json itself for now, since
    # the home-manager symlink into /nix/store is read-only, which breaks
    # `/effort` and other commands that write to settings.json. Nix-set
    # keys go through `claude.settings` (claude-settings.nix) instead.
    # ".claude/settings.json".source =
    #   ../../claude/settings.json;
  } // sharedSkillFiles;

  # Auto-compact at 300K tokens on models with a larger window. Claude Code
  # subtracts a ~33K reserve, so 300K triggers auto-compact around ~267K.
  # A lower limit costs more: each compaction rewrites the context at the
  # cache write price, while rereading a longer one is cheap. Sessions read
  # this at startup, so a running one keeps its old limit until reloaded.
  claude.settings.autoCompactWindow = 300000;
  # Codex compacts at 90% of the model's window by default, about 245K on
  # gpt-5.6-sol and 450K on gpt-6.1-sol. Compact at 187K instead.
  codex.settings.model_auto_compact_token_limit = 187000;
  codex.settings.features.memories = true;
  codex.settings.model_reasoning_summary = "auto";
  codex.settings.tool_output_token_limit = 25000;
  # One padded counter per request, plus a reminder after serial reads.
  # Tools can finish before PostModelRequest, so mark the batch at start.
  codex.settings.hooks = lib.genAttrs [
    "PreModelRequest"
    "PostModelRequest"
    "PostToolUse"
  ] (_: [{
    hooks = [{
      type = "command";
      command = "${lib.getExe agent-hooks} --codex";
    }];
  }]);
  claude.settings.tui = "fullscreen";
  claude.settings.agentPushNotifEnabled = true;
  # Report the tokens left after each batch of tool results, counting down
  # from a padded budget of 15M rather than to auto-compact. Claude Code
  # turns this on by itself only for models with the capability.
  claude.settings.env.CLAUDE_CODE_TOTAL_TOKENS_REMINDER = "padded-countdown";
  # Redirect pure single-command Bash sed/cat/head/tail reads to parallel Read.
  claude.settings.hooks.PreToolUse = [
    {
      matcher = "Bash";
      hooks = [
        {
          type = "command";
          command =
            "command -v agent-hooks >/dev/null 2>&1"
            + " && agent-hooks || true";
        }
      ];
    }
  ];
  # With this plugin, every agent that touches Rust starts its own ~2.5 GB
  # rust-analyzer and keeps it while the agent lives. Agents' builds report
  # the same errors, so leave it off.
  claude.settings.enabledPlugins."rust-analyzer-lsp@claude-plugins-official" =
    false;

  programs.home-manager.enable = true;

  # Ensure ~/env/sensitive.sh is always 600 (read/write only by the owner).
  home.activation.sensitiveEnvPerms =
    lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      if [ -f "$HOME/env/sensitive.sh" ]; then
        run chmod 600 "$HOME/env/sensitive.sh"
      fi
    '';

  # Restore lazy.nvim plugins to the tracked nvim/lazy-lock.json so every
  # host runs the same commits. lazy works from a per-host copy of the
  # lockfile (see nvim/lua/config/lazy.lua), seeded here from the tracked
  # file and restored by nvim/lua/lazy_headless.lua. The restore reads
  # this generation's ~/.config/nvim, so it runs after linkGeneration. It
  # also needs git and the plugins' build tools, which activation's PATH
  # lacks, so the profile's bin is prepended. Needs network, so failures
  # warn rather than fail the switch. A Lua error leaves headless nvim
  # waiting for input, so `cquit` follows it.
  home.activation.lazyNvimRestore =
    lib.hm.dag.entryAfter [ "linkGeneration" ] ''
      lazyLock="${config.xdg.stateHome}/nvim/lazy/lazy-lock.json"
      run mkdir -p "$(dirname "$lazyLock")"
      run cp ${../../nvim/lazy-lock.json} "$lazyLock"
      run chmod 644 "$lazyLock"
      run env PATH="${config.home.profileDirectory}/bin:$PATH" \
        LAZY_QUIET=1 ${pkgs.neovim}/bin/nvim --headless \
        "+lua require('lazy_headless').restore()" "+cquit 1" \
        || echo "lazy.nvim restore failed; run :Lazy restore in nvim" >&2
    '';

  # Skip building the `man home-configuration.nix` page. We never
  # use it, and its generation emits a noisy "options.json without
  # proper context" warning on every activation.
  manual.manpages.enable = false;
}
