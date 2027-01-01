---
name: paseo-orchestrate
description: >-
  Fan work out to long-running worker agents through Paseo instead of Claude
  Code's Task tool. Use when delegating work that may outlive one sitting,
  needs its own jj workspace or git worktree, or must survive the user
  stopping agents — "spawn Paseo workers", "fan out through Paseo", "run
  these in the background". The orchestrate skill decides what to delegate;
  this one is the mechanism.
---

# Paseo orchestrate

Workers are Paseo agents, created with `create_agent`, not Task agents from
the Agent tool. A Task child dies for good when the user presses Stop on
you, even while you are idle waiting on it: Claude Code marks it
user-stopped and refuses to resume it. A Paseo session survives Stop,
archive, app quit and daemon restart. Running commands can die on restart.
For long checks, save logs and per-step exit codes in the worker's workspace.
Keep them and any scratch harness through integration. Read the **paseo**
skill for the tool reference.

## Which mechanism

- **Paseo agent**: anything that may outlive this sitting, needs its own
  workspace, or the user may want to inspect or pause. Multi-hour
  implementation work is always this.
- **Agent tool**: short read-only lookups that finish inside the current
  turn (an Explore search). Never for work the user may need to pause.

## Spawning a worker

1. **Launch config.** Run `agent-limits` to learn which model family to
   start on. Call `list_profiles` and follow the **paseo** skill to choose
   that family's profile. Combine its provider and model into one
   `create_agent` field, e.g. `provider: "codex/gpt-5.4"`. Copy its
   `modeId`, `thinkingOptionId` and `systemPrompt` into `settings` and
   `options` into `settings.features`. If the model or a required mode
   is missing, use provider discovery. Omit absent optional settings.
2. **Workspace.** The worker owns its directory exclusively.
   - jj repo: from the repo, run
     `just -g workspace add <abs-dir> --no-paseo` to create the colocated
     jj workspace and bookmark. Do not register it as a Paseo workspace:
     the worker runs there through `create_agent`'s `cwd` and stays in
     your workspace, visible only in your subagents track. (`--no-paseo`
     also skips the recipe's own detached agent.) Only if the host rejects
     `cwd` as an unrecognized key, call `create_workspace` with
     `isolation: "local"`, `path: <abs-dir>`, `projectId` and `title`.
     Use your `projectId` from `list_workspaces`.
     Worktree isolation makes a git worktree jj does not know about.
   - git-only repo: call `create_workspace` with `isolation: "worktree"`,
     `mode: "branch-off"`, `branchName`, `baseBranch` and `title`.
   - Any worker workspace you do register sits beside the user's own in
     every Paseo list, so `title` names the parent:
     `<your workspace title>/<task>`, e.g. `09-30-general/description-hash`.
3. **Brief.** Give `create_agent` a `title` of at most 60 characters
   including any prefix, a self-contained `initialPrompt` and either
   `cwd: <abs-dir>` (jj) or the registered `workspaceId`. Check for a
   tool error before reading `agentId`.
   Use the **paseo-handoff** template for the task, context, relevant
   files, acceptance criteria and constraints. Include these instructions.
   - Wait for every check you start, including background jobs and CI,
     even where repo rules let other agents end a turn early.
   - End your final message with a line starting `DONE:` summarizing
     the result.
   - Send urgent news or questions directly to the orchestrator.
   - Keep Agent tool use short because those children do not survive Stop.
4. **Follow-up.** Leave `notifyOnFinish` on for workers. Paseo can
   suppress interim notices while work remains. Before ending a turn
   waiting on a worker, ensure a one-shot check is armed 20–30 minutes
   out and say when it fires. Have it read `get_agent_status` and
   `get_agent_activity`. An idle worker whose last message carries
   `DONE:` is finished. Don't busy-poll.

## One-shot checks

Use a one-shot `CronCreate`, or in Codex use `create_heartbeat` with
`maxRuns: 1` and a five-field cron in UTC unless you pass `timezone`.
Omit `name` or pick a fresh one each time. Reusing a name on the same
agent updates an unfinished heartbeat in place. Deleting the old ID
deletes the update, and a run still finishing can consume the new wake.
CLI `paseo heartbeat create` always creates another heartbeat.

Check the returned `id` and `nextRunAt`. A busy agent can miss a wake.
After a daemon restart or interruption, verify the worker's activity
even if the heartbeat says `completed`. Check for an existing wake before
rearming. On the fork, use `paseo heartbeat ls --json` in the agent and
`paseo schedule inspect <id> --json` for its `runs`. Use the exact ID.
MCP `list_schedules`, `inspect_schedule` and CLI `schedule logs` cover
only schedules that launch new agents.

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
- **was canceled** or **was stopped** means the response is partial.
  Treat the worker as paused. Do not integrate it, re-plan around it or
  spawn a replacement. Tell the user and wait for direction.
- For **was closed** or **finished** without `DONE:`, read
  `get_agent_activity` and check saved results. Treat a worker that
  stopped mid-step as paused. If it is waiting on named checks, arm
  the fallback waker from step 4 and carry on.
- If a worker **needs permission**, use `respond_to_permission` only for
  your descendants and within the brief. Leave a peer's request to its
  parent. Surface user decisions through Agent Center where the project
  uses it, otherwise ask the user.
- **errored**: read `get_agent_activity`, then send a follow-up or report.

## Pausing and resuming

Stop on a worker ends its current turn only. Its session, workspace, and
commits persist, and `send_agent_prompt` resumes it. Only its own Agent
tool children are lost, and it redoes those on resume.

## Teardown

Once you have reviewed and integrated a one-task worker's commits, tear the
worker down before you report:

1. Call `archive_agent` and check for `success: true`. Archiving ends the
   worker's heartbeats.
2. If you registered a workspace for the worker, call `archive_workspace`.
3. In a jj repo, run `just -g workspace remove <abs-dir>`.

Keep a worker that is paused, held, still working or due to wake later. If
unsure, keep the worker. If you lose track of your workers, list the ones not
yet archived:

```sh
paseo ls -g --background --json \
  --label "paseo.parent-agent-id=${PASEO_AGENT_ID:?}" | jq -r '.[].id'
```

A standing worker is one you keep giving tasks in one area, such as a
project's server or its docs. It may stay up with no end date, as long as
you compact it often, and always between two tasks that share little
context (see "Compacting workers and yourself"). Tear it down when its
area's work ends.
