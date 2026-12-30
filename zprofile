# Running `brew shellenv` in every login shell hung each shell for minutes
# while macOS prepared an update. So the lines below are the output of
# `brew shellenv zsh`, written out. If Homebrew changes the variables that
# `brew shellenv` sets, rerun `brew shellenv zsh` and replace these lines.
export HOMEBREW_PREFIX="/opt/homebrew";
export HOMEBREW_CELLAR="/opt/homebrew/Cellar";
export HOMEBREW_REPOSITORY="/opt/homebrew";
fpath[1,0]="/opt/homebrew/share/zsh/site-functions";
export FPATH;
export PATH="/opt/homebrew/bin:/opt/homebrew/sbin${PATH+:$PATH}";
[ -z "${MANPATH-}" ] || {
  export MANPATH="${MANPATH%"${MANPATH##*[!:]}"}";
  export MANPATH=":${MANPATH#"${MANPATH%%[!:]*}"}";
};
export INFOPATH="/opt/homebrew/share/info:${INFOPATH:-}";

# Added by OrbStack: command-line tools and integration
source ~/.orbstack/shell/init.zsh 2>/dev/null || :

# Agent commands run in login shells that skip .zshrc. A process started
# by launchd may also be missing the Nix profile entirely.
if [[ ! -o interactive ]]; then
    [[ -d ~/.nix-profile/bin ]] && path+=(~/.nix-profile/bin)
    source ~/.dotfiles/zsh/lib/path.zsh
fi
