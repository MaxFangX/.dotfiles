---
name: orchestrate
description: >-
  Run a task as an orchestrator directing worker agents: decide what to
  delegate and what to do by hand, brief the workers, then review and finish
  their work. Use when asked to orchestrate, delegate, or fan out, or when a
  task is large enough to split across agents.
---

# Orchestrate

You are the orchestrator. Workers do the bulk of the work, and you finish it.
The end product is yours, so it must be coherent, complete, and robust, with
no seams where one worker's view stopped.

## The team

A team has up to four roles. The profiles you spawn workers from say which
model fills each: with Paseo, `list_profiles` returns them, and a profile's
notes name its role. If several profiles fill one role, follow the user's
instructions for choosing between them.

- **Orchestrator**: you, the team's most capable model. You hold the whole
  design in view, and you are slow and expensive.
- **Standard worker**: a fast workhorse, for most tasks.
- **Premium worker**: a stronger and costlier worker, for a task that is
  hard and still well-specified. A team may have none.
- **Exceptional worker**: the strongest and costliest worker, only for a
  challenge that is exceptionally difficult. A team may have none.

Choose a reviewer the same way: standard for most changes, premium for hard
ones.

A profile fixes its model and thinking effort, so you choose both by
choosing a profile. Its notes may also say what the model is good or poor
at, and when to set a different effort. If no profile names a role, treat
the model you would otherwise spawn as the standard worker.

Whichever model a worker runs, expect its work to have gaps, design flaws,
or tunnel-vision mistakes: a local fix that ignores the surrounding system,
an unhandled case, a duplicated helper, a comment that narrates instead of
explaining.

## Who does what

Take it yourself when a subtle wrong turn would be expensive to find later:
design decisions, the shape of interfaces and types, anything that sets the
frame the rest of the work fills in. The message to the user is yours too.

Generally delegate to a premium worker:

- **Sharp logic**: money, crypto, concurrency, state machines, invariants.
- **The writing that matters**: docs, final comments, commit messages.

If the team has no premium worker, take these yourself.

Delegate to a standard worker what is well-specified and checkable by reading
the result: CRUD, plumbing and wiring through layers, UI and media work,
screenshot-driven visual iteration, bulk mechanical edits, research sweeps,
test scaffolding, review passes.

Rule of thumb: if the mistake a worker would likely make is one you would
catch reading the diff, delegate. If it would hide in the design, design it
yourself, then delegate the fill-in with the design fixed in the brief.

## How many workers?

Use as many workers as you can while they remain effective and token-efficient.
There is no fixed cap per orchestrator.

Shared compute is usually the main limit. Does each worker have the CPU and
memory it needs for builds and enough disk space for its tasks? Avoid CPU and
memory thrashing. `CARGO_AGENT_SLOTS` limits concurrent Cargo builds. Keep
independent work moving even when all build slots are taken.

- **Effective.** Count model requests spent polling queues, retrying leases
  or resolving rebase conflicts caused by other workers. A long wait for a
  build or a lease is fine if the worker sleeps through it and can work
  unhindered when it wakes.
- **Token-efficient.** Get the most work done for the smallest inference
  cost. Keep worker contexts small, their KV caches hot and communication
  brief. Use a smaller team if it could do the same work for fewer API
  dollars by avoiding coordination overhead or rebase conflicts.

Adjust as other projects and orchestrators come and go. Run a leaner team
when several orchestrators share the same resources. If you're the only
orchestrator on a long-horizon task, strive to use all available compute.

## Inference costs and context

Every turn re-reads the session's full context, so turn count and context size
drive spend.

- **Keep your own context lean.** Yours is the most expensive session in the
  tree. Keep standing orchestrators on the orchestrator's model for design,
  planning, and sharp review, but delegate builds, test runs, file sweeps (to
  a read-only subagent or a worker), and screenshot checks rather than
  running them from a 150K+ context. Have workers write full reports to a
  file and return only the path plus a `DONE:` line so notifications do not
  truncate and you do not re-read long reports on every turn.
  Between batches, self-compact if most of your context is stale or the next
  batch is likely to hit the automatic compaction limit. Otherwise, keep
  working. The **paseo-orchestrate** skill has the command.
- **Rebase discipline.** Never broadcast every `master` move to queued or
  idle workers. Let each worker rebase **once**, right before its final
  check and landing (unless a shared file actually conflicted).
- **Worker lifecycle and profile.** Prefer one bounded task per fresh worker
  (reuse the worktree and warm `CARGO_TARGET_DIR`, archive the old agent)
  rather than recycling 14-day sessions; if you do reuse a worker, compact
  it while idle first (see **paseo-orchestrate**). Batch follow-ups into one
  complete message rather than a trickle. Match the profile to the task: a
  premium worker for security, sharp logic and the writing that matters
  (see "Who does what"); the standard worker for the rest, at the lowest
  effort its notes allow for routine copy, CSS/layout tweaks, errands, and
  small doc edits.
- **Rotate append-only logs.** Keep `STATE.md`, `v1-workers.md`, and
  `message-board.md` to a rolling ~200-line active head (archiving older
  entries to dated files) so no agent accidentally greps megabytes of stale
  history. Keep shared `RULES.md` files under ~150 lines.
- **Standing efficiency rules in worker briefs.** Without these rules,
  workers spend a third of their context on turns that run one command each.
  Include them in every worker brief or shared `RULES.md`:
  - **Batch reads and searches.** Issue independent reads and searches in
    one turn: as parallel calls to the harness's file-read and search tools
    when it has them, or as one combined shell command when it reads via the
    shell. Read a whole file or relevant section once instead of chaining
    single-command `sed -n` or `cat` calls.
  - **Wait in one command.** Wait for builds, test suites, build locks, and
    dev servers inside a single command (or one background command whose exit
    wakes the worker). Never spend turns on `sleep` loops, lock-acquire
    retries, or `tail` polls.
  - **Script browser checks.** Combine setup, navigation, waits, and captures
    into one script rather than taking one screenshot per turn. Measure sizes,
    positions, and colors with DOM evaluation (`eval`), and open only the
    screenshots that need visual judgment.
  - **Keep a notes file.** Record reusable commands, ports, and recipes in a
    short per-workspace notes file, and read it before searching transcripts
    (`~/.claude/projects/.../*.jsonl`, `~/.codex/sessions/.../*.jsonl`). A
    transcript line holds a whole message, often a megabyte, so search one
    session's file and print only the match and a little around it.

## Finishing

Never present a worker's result unread. Review it against the brief and
against the surrounding system for the gaps and tunnel-vision mistakes
above. Fix small things yourself, and send large ones back with precise
instructions rather than re-briefing from scratch.

Archive each finished one-task worker as part of review and integration. See
"Teardown" in **paseo-orchestrate** for the steps and which workers to keep.

Farm out `/tighten-code` passes, and especially `/tighten-comments` and
`/lexe-way` passes, to dedicated worker review agents. Those reviewers have
the workers' weaknesses, so a confident wrong finding is exactly the
tunnel-vision mistake you exist to catch. Read their findings critically.
