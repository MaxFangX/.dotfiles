# Dotfiles

## Installation

### Nix + Home Manager

1. Install [Determinate Nix](https://docs.determinate.systems/determinate-nix/):

```bash
curl --proto '=https' --tlsv1.2 -sSf -L https://install.determinate.systems/nix | \
  sh -s -- install
```

2. Clone dotfiles:

```bash
git clone git@github.com:MaxFangX/.dotfiles.git ~/.dotfiles
```

3. Apply home-manager config (uses `hostname -s` to select config):

```bash
~/.dotfiles/bin/hms
```

After first run, `hms` is in PATH. To upgrade Nix later: `just nix-upgrade`

`hms` can't write outside your home. When it warns that a system file is
missing or stale, such as max2022's fseventsd watchdog, run the command it
names, which uses sudo.

4. Configure Determinate Nix (disables auto-GC, which otherwise deletes open
   `nix develop` shell envs every 2 hours). Run `just clean nix` manually
   after closing those shells.

```bash
cd ~/.dotfiles && just nix-setup
```

5. Set zsh as the default shell (installed by `hms`):

```bash
chsh -s $(which zsh)
```

Log out and back in for the change to take effect.

### Freeing disk space

Run `just clean preview` in `~/.dotfiles` to see what `just clean` would
remove. The default skips busy Cargo profiles and clears incremental
compilation caches untouched for 24 hours. It also removes backups made by
`just clean strip-transcript` after three days. The next Rust edit may take
longer to compile.

Save `just clean all` for an idle machine. It stops Gradle daemons, removes
build output and package caches, prunes toolchains and simulators, and
runs Nix garbage collection on the host and builder. See `just --list clean`
for individual sections.

### Font

lazy.nvim recommends installing a Nerdfont: https://www.nerdfonts.com/

I like "Menlo", so use "Meslo", a customized version of it:
https://www.nerdfonts.com/font-downloads

Install by opening in Finder and double clicking on the font:
- MesloLGMNerdFontMono-Bold.ttf
- MesloLGMNerdFontMono-BoldItalic.ttf
- MesloLGMNerdFontMono-Italic.ttf
- MesloLGMNerdFontMono-Regular.ttf

Notes:
- "LG\*" is font weight (LGL=Light, LGM=Medium, LGS=Semi-bold). Using LGM now.
- Don't need "Propo" (proportional) or "DZ" (alternate glyphs)

Configure iTerm2 to use the font: Settings > Profiles > Text > Font

This command can confirm whether the font was installed properly.

```vim
:echo join(map(range(0xE000, 0xF8FF), {_, v -> nr2char(v)}), '')
```
