---
name: paseo-orchestrate
description: Fan work out to long-running worker agents through Paseo instead of Claude Code's Task tool. Use when delegating work that may outlive one sitting, needs its own jj workspace or git worktree, or must survive the user stopping agents — "spawn Paseo workers", "fan out through Paseo", "run these in the background". The orchestrate skill decides what to delegate; this one is the mechanism.
---

# Paseo orchestrate

Workers are Paseo agents, created with `create_agent`, not Task agents from
the Agent tool. A Task child dies for good when the user presses Stop on
you, even while you are idle waiting on it: Claude Code marks it
user-stopped and refuses to resume it. A Paseo agent is a full session. It
survives Stop, archive, app quit, and daemon restart; the user can open it
as a tab, read it, and steer it; `send_agent_prompt` resumes it with its
context intact. Read the **paseo** skill for the tool reference.

## Which mechanism

- **Paseo agent**: anything that may outlive this sitting, needs its own
  workspace, or the user may want to inspect or pause. Multi-hour
  implementation work is always this.
- **Agent tool**: short read-only lookups that finish inside the current
  turn (an Explore search). Never for work the user may need to pause.

## Spawning a worker

1. **Launch config.** Call `list_profiles` and materialize the best profile
   into `create_agent` as the paseo skill describes. Set `settings.modeId`
   at creation; a worker without a mode bounces every permission request
   to you as a notification.
2. **Workspace.** The worker owns its directory exclusively.
   - jj repo: from the repo, run
     `just -g workspace add <abs-dir> --no-paseo` to create the colocated
     jj workspace and bookmark. Do not register it as a Paseo workspace:
     the worker runs there through `create_agent`'s `cwd` and stays in
     your workspace, visible only in your subagents track. (`--no-paseo`
     also skips the recipe's own detached agent.) Only if the host rejects
     `cwd` as an unrecognized key, register it the old way instead:
     `create_workspace { isolation: "local", path: <abs-dir>, projectId, title }`
     with your `projectId` from `list_workspaces`, never worktree
     isolation, which makes a git worktree jj does not know about.
   - git-only repo: `create_workspace { isolation: "worktree", mode: "branch-off", branchName, baseBranch, title }`;
     Paseo makes the worktree, so the workspace is unavoidable.
   - Any worker workspace you do register sits beside the user's own in
     every Paseo list, so `title` names the parent:
     `<your workspace title>/<task>`, e.g. `09-30-general/description-hash`.
3. **Brief.** `create_agent` with a `title`, an `initialPrompt` that stands
   alone (the worker starts with zero context), and either `cwd: <abs-dir>`
   (jj) or the `workspaceId` from `create_workspace` (git-only).
   Use the briefing template from the **paseo-handoff** skill: task,
   context, relevant files, acceptance criteria, constraints. Add four
   standing instructions: wait for every check you start, in the
   foreground or by blocking on the background task, so the turn ends
   only when the work is done (repo rules that say to end a turn before
   CI finishes do not apply to a worker); end that final message with a
   line starting `DONE:` summarizing what landed; before then, send the
   orchestrator any question or news it must see as a message (step 4);
   and keep Agent tool use short because those children do not survive a
   Stop.
4. Leave `notifyOnFinish` on, but never rely on it alone. Paseo reports
   each turn your prompt starts, however it ends. A later turn that the
   worker starts on its own, as when a background task wakes it, reaches
   you only if it errored, was stopped, needs permission, or its last
   message has a line starting `DONE:`. So a worker that finishes without
   that line finishes silently. Whenever a notification arrives without a
   `DONE:` line, or none has arrived by the time the work should plausibly
   be done, arm a fallback waker: a one-shot `CronCreate` 20-30 minutes
   out that reads `get_agent_status` and `get_agent_activity`. An idle
   worker whose last message carries `DONE:` is finished, notification
   or not. Never end your own turn with a worker outstanding and no waker
   armed; say in your status message what is armed and when it fires.
   Don't busy-poll.

## Compacting workers and yourself

The **orchestrate** skill says when to compact a worker. The command:

```sh
env -u PASEO_AGENT_ID paseo send <id> /compact
```

It interrupts a running turn, so run it only on an idle worker. It returns
when the compaction is done. A prompt sent in an agent's name arrives as
text, not as a command, so the CLI sends this one with `PASEO_AGENT_ID`
unset.

Paseo has no native self-compact tool, and sending `/compact` to yourself
synchronously interrupts your active turn. To self-compact between batches,
write your current state to disk first, then, as the last command of your
turn, run `self-compact.sh` from this skill's directory with what the summary
must keep:

```sh
<skill dir>/self-compact.sh "Keep active worker ids and the state file path."
```

It returns at once, and sends you `/compact` with that text once Paseo shows
you idle. It gives up if your turn has not ended after 30 minutes.

Where the harness shows you no context size, as Codex doesn't, Paseo has the
input tokens of one of your last requests:

```sh
paseo inspect "$PASEO_AGENT_ID" --json | jq .LastUsage.InputTokens
```

When a `/compact` turn ends, Paseo does not mark the agent unread and does
not notify the agent's parent.

## The shared repo while workers run

Workers share your commit graph and op log. Do not rewrite commits below a
running worker's base in the main workspace: a squash, absorb, or rebase
there leaves the worker's working copy stale and its `@` divergent, and the
recovery is where uncommitted work gets lost (see the **jj** skill on stale
working copies). Land your own fixups above their bases, or wait for the
notification before you touch the stack.

## Without the MCP tools

When the `mcp__paseo__*` tools are missing (a session started before tool
injection was turned on, or a provider without MCP), the `paseo` CLI covers
the same flow; use it rather than falling back to the Agent tool:

```sh
paseo workspace create --isolation local --path <dir> --project <id>
paseo run -d --workspace <id> --mode <mode> "<prompt>"
paseo agent wait <id>      # no finish notification; wait instead
paseo send --no-wait <id> "<follow-up>"
```

There is no `list_profiles` equivalent. Gotchas the CLI help gets wrong:

- `--mode` takes the provider's mode id. Claude's are `default`, `plan`,
  `acceptEdits`, `bypassPermissions`; the help's `bypass` is not one.
- `paseo send` returns after the turn. Its background flag is `--no-wait`;
  there is no `-d` (that is `paseo run`'s).

## Reading notifications

- **finished**, last message has a `DONE:` line: review its commits in its
  workspace, then integrate or send fixes with `send_agent_prompt`.
- **was stopped**: the user paused it. The response is partial. Do not
  integrate it, re-plan around it, or spawn a replacement. Tell the user
  it is paused and wait; a later `send_agent_prompt` continues it where
  it left off.
- **finished** without a `DONE:` line: either the user paused it, or it
  ended a turn to wait on background checks despite the brief. Read
  `get_agent_activity`: a paused worker stopped mid-step; a waiting one
  names the checks it is watching. Treat a paused worker as above. For a
  waiting one, arm the fallback waker from step 4 and carry on.
- **needs permission**: `respond_to_permission` when the brief covers the
  request, otherwise surface it to the user.
- **errored**: read `get_agent_activity`, then send a follow-up or report.

## Pausing and resuming

Stop on a worker ends its current turn only. Its session, workspace, and
commits persist, and `send_agent_prompt` resumes it. Only its own Agent
tool children are lost, and it redoes those on resume. If you lose track of
worker ids after a compaction, `list_agents` filtered by `cwd` recovers
them.

## Teardown

A worker's checkout is scaffolding, not a deliverable. Once you have
integrated its commits and reviewed the result, tear it down in this order:
`archive_agent` on the worker; `archive_workspace` if you registered a
workspace for it; then `just -g workspace remove <abs-dir>` (jj repos) to
drop the jj workspace and directory. Every one-task worker goes before you
report, except one the user paused, which stays up until the user decides.

A standing worker is one you keep giving tasks in one area, such as a
project's server or its docs. It may stay up with no end date, as long as
you compact it often, and always between two tasks that share little
context (see "Compacting workers and yourself"). Tear it down when its
area's work ends.
