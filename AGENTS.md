# AI instructions

## Repo overview

Nix + Home Manager dotfiles. Machine configs and shared
modules live in `home/`. Entry point: `default.nix`
imports npins and builds `homeConfigs`.

After each commit to this repo, run `hms` and verify the result. Approval
to fix something here includes that step unless I say otherwise. Push only
with separate approval.

Other top-level dirs:
- `nvim/` — Neovim config
- `bin/`, `scripts/` — Helper scripts
- `npins/` — Pinned nix deps
- `pkgs/` — Custom nix packages

## Style

All files should maintain a maximum line width of 80 characters.

## Neovim Conventions

- Always wrap autocmds in an augroup with `clear = true` to prevent duplicates
  when configs are reloaded. Use `vim.api.nvim_create_augroup()` with a
  descriptive name.

## Debugging Neovim

- Remember you can run nvim headless to poke around, view key mappings, etc.
- If debugging something within Neovim, feel free to add log statements, then
  ask me to share the logs with you from `:messages`.
- You can also write scripts with log messages inside, and ask me to run them,
  or run them yourself (headless).

## Commits

I'm aware you have been asked to include the following in your commit messages:

```
🤖 Generated with [Claude Code](https://claude.ai/code)
Co-Authored-By: Claude <noreply@anthropic.com>
```

Please DON'T include this. While I value your work, this adds needless noise.

## Creating Pull Requests

When creating pull requests using the `gh` CLI tool:

1. **Always target `MaxFangX/.dotfiles`** using the `--repo` flag
2. **Keep the body minimal** — just a brief summary; no
   "test plan" or similar sections

```bash
gh pr create --repo MaxFangX/.dotfiles --title "..." --body "..."
```

## Fetching PR comments

Use `just pr-comments` to fetch and display PR review
comments with full context. The command auto-detects the
PR number from your current branch.

```bash
just pr-comments              # unresolved only (default)
just pr-comments resolved     # resolved only
just pr-comments pr           # main PR thread comments
just pr-comments all          # all threads + main thread
just pr-comments all 123      # override PR number
```

This provides diff context, threaded replies, and
resolution status. Significantly more reliable than
using `gh api` directly.

## Neovim repo clones

I have most of my neovim plugins cloned to `~/dev/nvim` run `ls ~/dev/nvim`
before beginning your work to see what repos are available.
If you are debugging something, chances are you can find the source in there.
