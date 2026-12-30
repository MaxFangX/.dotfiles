#!/usr/bin/env bash
set -euo pipefail

# Remove a jj workspace and its colocated git worktree, safely. The jj analog
# of `worktree remove`: forgets the workspace, deletes the worktree + directory,
# and preserves any un-integrated commits — jj never drops committed work, so
# they survive as anonymous heads (`jj log`) unless you pass --force.
# Usage: just -g workspace remove <dir> [--force] [--keep-branch]
# A relative <dir> that lands inside the repo is reinterpreted as a path under
# the repo's workspaces dir (see resolve-dir.sh).

for arg in "$@"; do
    if [[ "$arg" == --help || "$arg" == -h ]]; then
        echo "Usage: just -g workspace remove <dir> [--force] [--keep-branch]"
        exit 0
    fi
done

source "$(dirname "${BASH_SOURCE[0]}")/resolve-dir.sh"

dir="$(resolve_workspace_dir "$1")"
shift
args="$*"

# --force/-f: remove even a dirty worktree, and abandon un-integrated commits.
force=false
if [[ " $args " == *" --force "* || " $args " == *" -f "* ]]; then
    force=true
fi

# --keep-branch: preserve the workspace's bookmark and every commit on it,
# e.g. when the branch backs a pinned git dependency. Only the workspace
# itself (and, with --force, commits above the bookmark) is removed.
keep_branch=false
if [[ " $args " == *" --keep-branch "* ]]; then
    keep_branch=true
fi

# Workspace name follows the `workspace add` convention: the path basename.
# Capture the list once and match a here-string: piping into `grep -q` would
# let grep close the pipe on match, SIGPIPE-killing jj mid-write, which under
# `pipefail` reads as a non-match for any workspace that isn't listed last.
name="$(basename "$dir")"
workspaces="$(jj workspace list)"
if ! grep -q "^$name:" <<<"$workspaces"; then
    echo "workspace remove: no jj workspace named '$name'." >&2
    if [[ -e "$dir" ]]; then
        echo "If $dir is the leftover of a failed remove, delete it by hand:" >&2
        echo "  rm -rf '$dir' && git worktree prune" >&2
    fi
    echo "Known workspaces:" >&2
    echo "$workspaces" >&2
    exit 1
fi

# Refuse to remove the workspace we're standing in — it can't delete its own
# directory, and losing the primary would orphan the repo. Run from another
# workspace (usually the main one).
tgt="$(cd "$dir" 2>/dev/null && pwd -P || true)"
if [[ -n "$tgt" && "$tgt" == "$(jj root)" ]]; then
    echo "workspace remove: refusing to remove the current workspace ($tgt)." >&2
    echo "Run this from the main workspace." >&2
    exit 1
fi

# Guard uncommitted work. A colocated workspace exposes its working-copy (@)
# changes as a dirty git tree (git HEAD tracks @-), so a non-empty @ reads as
# dirty. Refuse rather than discard it, unless --force. We check here instead
# of leaning on `jj workspace forget --cleanup`, which forgets the workspace
# regardless and merely skips the worktree — leaving a half-removed state.
dirty="$(git -C "$dir" status --porcelain 2>/dev/null || true)"
if [[ "$force" != true && -n "$dirty" ]]; then
    echo "workspace remove: '$dir' has uncommitted changes." >&2
    echo "Commit them (jj commit), or pass --force to discard it." >&2
    exit 1
fi

# Measure the directory's size in the background, overlapping the jj queries
# below, to report the space freed at the end.
echo "Measuring disk usage of $dir..."
du_out="$(mktemp)"
du -sh "$dir" > "$du_out" 2>/dev/null &
du_pid=$!

# Resolve the integration baseline (jj's trunk() ~ git origin/HEAD). trunk()
# degrades to root() without a remote, which would count shared commits as
# un-integrated; fall back to the local default bookmark in that case.
nonempty() { jj log --no-pager --no-graph -r "$1" -T '"x"' 2>/dev/null; }
base='trunk()'
if [[ -z "$(nonempty 'trunk() ~ root()')" ]]; then
    base='root()'
    for bm in main master; do
        if [[ -n "$(nonempty "present($bm)")" ]]; then
            base="$bm"
            break
        fi
    done
fi

# Resolve the workspace's bookmark (created by workspace add). It follows the
# same path derivation as workspace add — namespaced under worktrees/ or
# workspaces/, not the basename workspace name — and is empty if no such
# bookmark exists.
if [[ "$dir" == *"worktrees/"* ]]; then
    bookmark="${dir#*worktrees/}"
elif [[ "$dir" == *"workspaces/"* ]]; then
    bookmark="${dir#*workspaces/}"
else
    bookmark="$(basename "$dir")"
fi
[[ -n "$(nonempty "present($bookmark)")" ]] || bookmark=""

# Capture the workspace's un-integrated, non-empty commits before forgetting.
# jj keeps them as anonymous heads afterward (work is never lost); we report
# them, or abandon them with --force. Their change IDs survive the forget.
# Only count commits exclusive to this workspace: commits also reachable from
# another workspace's working copy or another bookmark (e.g. the repo's
# unpushed local stack, which the workspace was based on) aren't orphaned by
# the forget, so they aren't this workspace's work to report.
# Ancestry alone overcounts after a rebase-merge (GitHub rewrites the SHAs and
# git carries no change-id metadata), so split off commits whose patch already
# exists on the base per `git cherry`; those are integrated, just renamed.
shared="(working_copies() ~ ${name}@) | (bookmarks() ~ bookmarks(exact:\"${bookmark}\"))"
# With --keep-branch the bookmark survives the removal, so its commits
# aren't orphaned and aren't candidates for report or abandon.
if [[ "$keep_branch" == true ]]; then
    shared="(working_copies() ~ ${name}@) | bookmarks()"
fi
pairs="$(jj log --no-pager --no-graph \
    -r "(${base}..${name}@) ~ empty() ~ ::(${shared})" \
    -T 'change_id.short() ++ " " ++ commit_id ++ "\n"' 2>/dev/null \
    | grep -v '^$' || true)"
integrated=""
leftover=""
if [[ -n "$pairs" ]]; then
    head_commit="$(jj log --no-pager --no-graph -r "${name}@" -T 'commit_id')"
    base_commit="$(jj log --no-pager --no-graph -r "$base" -T 'commit_id')"
    merged="$(git -C "$(jj root)" cherry "$base_commit" "$head_commit" \
        | awk '$1 == "-" { print $2 }')"
    integrated="$(awk 'NR == FNR { m[$1]; next } $2 in m { print $2 }' \
        <(printf '%s\n' "$merged") - <<<"$pairs")"
    leftover="$(awk 'NR == FNR { m[$1]; next } !($2 in m) { print $1 }' \
        <(printf '%s\n' "$merged") - <<<"$pairs")"
fi
count=0
[[ -n "$leftover" ]] && count="$(printf '%s\n' "$leftover" | wc -l | tr -d ' ')"

# Forget the workspace and remove its git worktree + directory. The tree is
# clean here (guarded above) unless --force, which we pass through so a dirty
# worktree is removed too.
wait "$du_pid" || true
echo "Deleting $dir..."
if [[ "$force" == true ]]; then
    jj workspace forget "$name" --cleanup --force
else
    jj workspace forget "$name" --cleanup
fi

# `--cleanup` only warns when deleting the directory fails, as when an editor
# or rust-analyzer recreates files under it mid-delete. Retry once, then finish
# the jj bookkeeping below and report the leftover with a nonzero exit.
leftover_dir=false
if [[ -e "$dir" ]]; then
    rm -rf "$dir" 2>/dev/null || true
    git worktree prune
    [[ -e "$dir" ]] && leftover_dir=true
fi

# Immediately archive the workspace's record in the paseo app, if any. The
# daemon only notices the missing directory on a workspace-list refetch, so
# without this poke the stale record lingers in the UI. Best-effort no-op
# when paseo, jq, or the daemon is unavailable.
if [[ -n "$tgt" ]] && command -v paseo >/dev/null && command -v jq >/dev/null; then
    ws_id="$(paseo workspace ls --json 2>/dev/null \
        | jq -r --arg d "$tgt" '.[] | select(.cwd == $d) | .workspaceId' \
        | head -n1 || true)"
    if [[ -n "$ws_id" ]]; then
        paseo workspace archive "$ws_id" >/dev/null \
            && echo "Archived paseo workspace $ws_id for $tgt" || true
    fi
fi

# Abandon preserved commits that are content-identical to commits already on
# the base — rebase-merge leftovers, not real work. Descendant un-integrated
# commits get rebased in place; their change IDs (reported below) survive.
if [[ -n "$integrated" ]]; then
    # shellcheck disable=SC2086
    jj abandon $integrated
    n="$(printf '%s\n' "$integrated" | wc -l | tr -d ' ')"
    echo "Abandoned $n integrated commit(s) whose patches are already on $base"
fi

# Delete the workspace's bookmark unless --keep-branch. jj deletes
# bookmarks pointing at abandoned commits, so the `jj abandon` above may
# have already deleted it.
delete_bookmark() {
    if [[ "$keep_branch" != true && -n "$bookmark" \
        && -n "$(nonempty "present($bookmark)")" ]]; then
        jj bookmark delete "$bookmark"
    fi
}
bm_fate="deleted bookmark"
[[ "$keep_branch" == true ]] && bm_fate="kept bookmark"

# Handle the bookmark and preserved commits, mirroring worktree remove's
# branch handling. Delete the bookmark and drop the commits when the work is
# integrated (count 0) or forced; otherwise keep both and report.
if [[ "$count" -eq 0 ]]; then
    delete_bookmark
    echo "Removed workspace '$name' at $dir${bookmark:+ and $bm_fate '$bookmark'}"
elif [[ "$force" == true ]]; then
    delete_bookmark
    # shellcheck disable=SC2086
    jj abandon $leftover
    echo "Removed workspace '$name' at $dir and abandoned $count un-integrated commit(s)${bookmark:+, $bm_fate '$bookmark'}"
else
    ids="$(printf '%s ' $leftover)"
    echo "Removed workspace '$name' at $dir${bookmark:+ (kept bookmark '$bookmark')}"
    echo "Kept $count un-integrated commit(s) as anonymous heads: ${ids}"
    echo "Integrate: jj rebase -r <id> -d <dest>   Discard: jj abandon ${ids}"
fi

# Report the space freed.
size="$(awk '{ print $1 }' "$du_out")"
rm -f "$du_out"
if [[ -n "$size" ]]; then
    echo "Freed $size of disk space"
fi

if [[ "$leftover_dir" == true ]]; then
    echo "workspace remove: forgot workspace '$name', but $dir still exists." >&2
    echo "Delete it by hand: rm -rf '$dir' && git worktree prune" >&2
    exit 1
fi
