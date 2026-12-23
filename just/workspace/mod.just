# Colocated jj workspace management, the jj analog of the `worktree` module,
# run from anywhere with `just -g workspace <recipe>`. A workspace is a git
# worktree with a colocated .jj, so all workspaces share one commit graph and
# op log. Each recipe acts on the repo in your current directory (`[no-cd]`);
# the logic lives in the sibling scripts, located via `source_directory()`.

set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments := true

# Create a jj workspace. --paseo starts an agent, --no-agent only registers.
[no-cd]
add dir *args:
    @{{ source_directory() }}/add.sh "$@"

# Remove a jj workspace and its colocated git worktree, safely.
[no-cd]
remove dir *args:
    @{{ source_directory() }}/remove.sh "$@"
