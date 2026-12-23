#!/usr/bin/env bash
set -euo pipefail

# Create a colocated jj workspace (+ git worktree) at <dir>. Best run from the
# repo. The jj analog of `worktree add`: all workspaces share one commit graph
# and op log, and each gets a real `.git` so git tooling still works inside.
# Usage: just -g workspace add <dir> [--base <rev>] [--paseo | --no-agent]
# A relative <dir> that lands inside the repo is reinterpreted as a path under
# the repo's workspaces dir (see resolve-dir.sh).

source "$(dirname "${BASH_SOURCE[0]}")/resolve-dir.sh"

dir="$(resolve_workspace_dir "$1")"
shift

# --paseo registers the workspace and starts an agent. --no-agent
# registers it alone. --no-paseo overrides both flags.
# --base <rev> bases a new branch on <rev> instead of trunk().
register=false
skip_paseo=false
agent=true
base=""
while [[ $# -gt 0 ]]; do
    case "$1" in
        --paseo) register=true ;;
        --no-paseo) skip_paseo=true ;;
        --no-agent)
            register=true
            agent=false
            ;;
        --base)
            if [[ $# -lt 2 ]]; then
                echo "workspace add: --base requires a revision" >&2
                exit 1
            fi
            base="$2"
            shift
            ;;
        *)
            echo "workspace add: unknown argument '$1'" >&2
            exit 1
            ;;
    esac
    shift
done

# `jj workspace add` creates the git worktree itself and auto-colocates (a
# real `.git` alongside `.jj`) when the current workspace is colocated. Bail
# if it isn't, rather than silently producing a non-colocated workspace.
# Colocation needs a jj built with worktree support (jj-vcs/jj#8667); see
# pkgs/jj.
root="$(jj root)"
if [[ ! -e "$root/.git" ]]; then
    echo "workspace add: this jj repo isn't colocated ($root has no .git)." >&2
    echo "Colocate the primary worktree ('jj git init --colocate' there)," >&2
    echo "or promote this one with 'just -g worktree set-primary'." >&2
    exit 1
fi

# Derive the branch name from the path, mirroring `worktree add`: everything
# after "worktrees/" or "workspaces/" (supports developer-namespaced
# branches), else the basename. jj workspace names can't contain '/', so the
# workspace is keyed by the basename while this namespaced name is the
# bookmark.
# e.g. ~/lexe/worktrees/max/07-01-foo -> bookmark max/07-01-foo, ws 07-01-foo
if [[ "$dir" == *"worktrees/"* ]]; then
    branch="${dir#*worktrees/}"
elif [[ "$dir" == *"workspaces/"* ]]; then
    branch="${dir#*workspaces/}"
else
    branch="$(basename "$dir")"
fi
name="$(basename "$dir")"

if [[ -d "$dir/.jj" ]]; then
    echo "workspace add: $dir already exists." >&2
else
    # Create the colocated workspace. Like `worktree add`, check out an
    # existing bookmark at its tip; otherwise base the workspace on --base if
    # given, else trunk() (master/main), and start a fresh bookmark there.
    # Basing on trunk() rather than the current workspace's parent keeps new
    # branches rooted on master even when this runs from a side workspace
    # parked mid-stack.
    if [[ -n "$(jj log --no-pager --no-graph -r "present($branch)" \
        -T '"x"' 2>/dev/null)" ]]; then
        if [[ -n "$base" ]]; then
            echo "workspace add: branch '$branch' already exists;" \
                "--base only applies to new branches" >&2
            exit 1
        fi
        jj workspace add --name "$name" --revision "$branch" "$dir"
        new_branch=false
    else
        jj workspace add --name "$name" --revision "${base:-trunk()}" "$dir"
        new_branch=true
    fi

    # Check the bookmark out in git so the worktree starts *on* the branch (its
    # tip) and pushes as `$branch`. For a new branch, first point the bookmark
    # at the shared parent (@-); basing at @- rather than @ keeps an empty
    # working-copy commit out of the branch history. The first `jj commit`
    # detaches git HEAD (jj's native model), so this `git switch` only sets the
    # starting point; move the bookmark with `jj bookmark set $branch` before
    # pushing.
    (
        cd "$dir"
        [[ "$new_branch" == true ]] && jj bookmark create "$branch" -r @-
        jj git export
        git switch "$branch"
    )

    # Carry over the current worktree's .env and .vim, mirroring `worktree
    # add`. Both are no-ops when absent.
    if [[ -f .env ]]; then
        cp .env "$dir/.env"
    fi
    if [[ -d .vim ]]; then
        ln -sf "$(pwd)/.vim" "$dir/.vim"
    fi

    echo "Created colocated jj workspace at $dir on branch $branch"
fi

# Register the workspace in paseo under the repo's existing project, so it
# shows up in the Paseo UI. Left to itself, paseo files a worktree it first
# sees by path as its own project, cutting it off from the repo's other
# workspaces; `paseo run` has no --project flag, so create the record first and
# hand it the id. Needs the paseo CLI, jq, and a running daemon.
#
# Every paseo call here names its project or workspace explicitly, so drop the
# calling shell's agent context. Terminals inside Paseo export PASEO_AGENT_ID
# and PASEO_WORKSPACE_ID, and the daemon rejects workspace creation outright
# when that agent is no longer running.
unset PASEO_AGENT_ID PASEO_WORKSPACE_ID
ws_id=""
if [[ "$register" == true && "$skip_paseo" == false ]]; then
    if ! command -v paseo >/dev/null || ! command -v jq >/dev/null; then
        echo "workspace add: paseo or jq not on PATH; skipping paseo." >&2
    else
        main_root="$(dirname "$(git -C "$dir" rev-parse \
            --path-format=absolute --git-common-dir)")"
        project_id="$(paseo project ls --json 2>/dev/null \
            | jq -r --arg p "$main_root" \
                '.[] | select(.path == $p) | .projectId // empty' \
            | head -n1 || true)"
        if [[ -n "$project_id" ]]; then
            ws_id="$(paseo workspace create --isolation local --path "$dir" \
                --project "$project_id" --json \
                | jq -r '.workspaceId // empty' || true)"
        fi
        if [[ -z "$ws_id" ]]; then
            echo "workspace add: couldn't register $dir under the paseo project of" >&2
            echo "$main_root (daemon down, or that dir isn't a paseo workspace)." >&2
            echo "Skipping the paseo agent." >&2
        fi
    fi
fi

# Start a detached paseo agent in the new workspace (sends "/jj coedit" to Opus).
# Name the model by its exact ID: Paseo's model list has no aliases like `opus`.
#
# `paseo run` picks its workspace by precedence: --workspace, then the calling
# agent's workspace (PASEO_AGENT_ID, unset above), then PASEO_WORKSPACE_ID,
# then a fresh workspace *and project* for the cwd. So only ever run with an
# explicit --workspace, since the fallback is the stray project avoided above.
if [[ -n "$ws_id" && "$agent" == true ]]; then
    (
        cd "$dir"
        paseo run "/jj coedit" \
            --provider claude/claude-opus-5-5 --thinking xhigh \
            --mode bypassPermissions --detach --workspace "$ws_id"
    )
fi
