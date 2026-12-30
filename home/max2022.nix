# max2022 — macOS dev machine
{
  pkgs,
  lib,
  sources,
  wdk-cli,
  ...
}:
let
  # Environment of agents' commands, for bin/cargo (see below).
  agentCargoEnv = {
    CARGO_BUILD_JOBS = "4";
    CARGO_AGENT_SLOTS = "2";
  };
in
{
  imports = [
    ./mods/agent-browser.nix # CDP-driven Brave for agent web research
    ./mods/claude-mcp.nix # MCP sync; servers live in ~/max2022
    ./mods/dev-lexe.nix
    ./mods/fseventsd-watchdog.nix # Restarts fseventsd when it leaks
    ./mods/lexe-cloud.nix # lexe.cloud's CLI and its browser skill
    ./mods/zen.nix # Zen Browser prefs (user.js)
  ];

  home.packages = [
    wdk-cli # Tether WDK agent wallet; bring-up lives in ~/max2022 (wdk-up)

    # PDF tools for agents. Claude Code's Read tool renders a PDF with
    # poppler's pdftoppm.
    pkgs.pandoc
    pkgs.poppler-utils
    pkgs.typst
  ];

  # Copy .app bundles into ~/Applications/Home Manager Apps instead of
  # symlinking them; Spotlight doesn't index symlinked apps.
  targets.darwin.copyApps.enable = true;
  targets.darwin.linkApps.enable = false;

  # macOS rewrites a quick double-space as ". " (System Settings >
  # Keyboard > Input Sources > Edit > "Add period with double-space").
  # That injects a stray `.` into nvim's <Space><Space> leader chord,
  # where normal-mode `.` silently repeats the last change. Disabled for
  # iTerm2 only, so the substitution still works in prose apps.
  targets.darwin.defaults."com.googlecode.iterm2" = {
    NSAutomaticPeriodSubstitutionEnabled = false;
    # Background tabs get an unread-style dot on any output at all.
    ShowNewOutputIndicator = false;
  };

  # ⌘P prints in most apps, through a menu item titled "Print…" or
  # "Print...", and in iTerm2 through Shell > Print > Screen. An App
  # Shortcut whose key is NUL leaves its menu item with no shortcut, and
  # `defaults write` turns '\0' into a NUL. targets.darwin.defaults can't
  # write a NUL, so an activation script writes the shortcuts. An app
  # reads them when it launches.
  home.activation.unbindPrint = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run /usr/bin/defaults write -g NSUserKeyEquivalents \
      -dict-add "Print…" '\0' "Print..." '\0'
    run /usr/bin/defaults write com.googlecode.iterm2 NSUserKeyEquivalents \
      -dict-add Screen '\0'
  '';

  homebrew.casks = [
    "halloy"
    "orbstack"
    "qlcolorcode"
    "qlimagesize"
    "qlmarkdown"
    "qlstephen"
    "quicklook-video"
    "quicklook-json"
    "quicklookase"
    "rar"
    "tad" # Quick Look can't render tables, so a GUI CSV/TSV viewer
  ];

  # Keep Claude Code transcripts three years on this machine, and none
  # from confidential sessions; other hosts get Claude Code's 30-day
  # default for both.
  claude.settings.cleanupPeriodDays = 1095;
  confidential.inMemorySessions = true;

  # Agents reach these services through the servers in ~/max2022/mcp.nix.
  claude.settings.disableClaudeAiConnectors = true;

  # Agents build in parallel, and each cargo otherwise runs a job per core,
  # which on 32 GB pushes the Mac deep into swap. So cap each build at 4
  # jobs, and let at most 2 agent builds run at once (see bin/cargo).
  claude.settings.env = agentCargoEnv;
  codex.settings.shell_environment_policy.set = agentCargoEnv;

  # Agents commit to lexe-projects as the lexe-agent GitHub account, with
  # Max as co-author, as on lexe-dev-hetzner. jj matches the main repo's
  # path even from its workspaces under ~/lexe/worktrees/ai/.
  programs.jujutsu.settings."--scope" = [
    {
      "--when".repositories = [ "~/lexe/org/lexe-projects" ];
      user = {
        name = "Lexe Agent";
        email = "noreply@lexe.app";
      };
      templates.commit_trailers =
        ''"Co-authored-by: Max Fang <hello@maxfa.ng>"'';
    }
  ];
  # The same for plain `git commit`: in the main repo and its linked
  # worktrees, whose git dirs live in .git/worktrees/ (gitdir), and in
  # any other clone of it, by its remote.
  programs.git.includes =
    map
      (condition: {
        inherit condition;
        contents = {
          user = {
            name = "Lexe Agent";
            email = "noreply@lexe.app";
          };
          core.hooksPath = toString (pkgs.linkFarm "lexe-projects-git-hooks" {
            prepare-commit-msg = ./lexe-dev-hetzner/prepare-commit-msg;
          });
        };
      })
      [
        "gitdir:~/lexe/org/lexe-projects/"
        "hasconfig:remote.*.url:git@github.com:lexe-app/lexe-projects.git"
      ];

  home.username = "fang";
  home.homeDirectory = "/Users/fang";
  home.stateVersion = "25.05";

  home.file = {
    ".ideavimrc".source = ../nvim/init.lua;
    ".config/karabiner/assets/complex_modifications"
      .source =
      ../karabiner/assets/complex_modifications;
  } // lib.optionalAttrs pkgs.stdenv.isDarwin {
    "Library/Application Support/iTerm2/DynamicProfiles/maxfangx.json"
      .source = ../iterm2-profile-maxfangx.json;
  };
}
