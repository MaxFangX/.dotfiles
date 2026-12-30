---
name: skill-sync
description: >-
  Sync agent skills between dotfiles (ai/skills/) and their peer repos:
  lexe's .agents/skills/ (both ways) and the Paseo fork's skills/ (from
  only); and, by hand, max2022's agent-center and lexe-crm skills with
  lexe-projects. Use when asked to sync, diff, upstream, or vendor skills,
  or after editing a shared skill in either repo.
---

# Skill sync

`just skills-diff <peer>` and `just skills-sync <peer> from|to [skill...]`,
run from ~/.dotfiles, do the copying.

## What is shared

Everything synced between dotfiles and lexe is on this list, which `SHARED`
in `just/skill-sync.sh` repeats:

- skills: codex-review, jj, jj-rebase, lexe-way, orchestrate,
  product-design, q, tighten, tighten-code, tighten-comments, tighten-prose
- `just/workspace/`, by hand (below)

lexe-projects takes a shorter list, which `SHARED` repeats for that peer:
product-design, tighten-prose.

Nothing else is synced in either direction, by the script or by hand,
but for the two max2022 skills at the end. A skill joins the list only
when I say so, not when it is created.
`sharedSkillNames` in `home/mods/core.nix` deploys every dotfiles skill and
is not this list.

## Peers

- **lexe** (`~/lexe/org/lexe/.agents/skills`): synced both ways.
- **lexe-projects** (`.agents/skills`): synced both ways. Other agents park
  in its main checkout, so the script reads and writes a workspace of its
  own, `~/lexe/worktrees/ai/skill-sync`, on the bookmark `ai/skill-sync`.
  If the workspace is gone, make it from the main checkout with
  `just -g workspace add ~/lexe/worktrees/ai/skill-sync --no-paseo`.
  Before a sync, rebase the bookmark onto master. Landing on master follows
  that repo's rules: a claim on its message board, then the push.
- **paseo** (`~/dev/paseo/skills`, my Paseo fork): synced `from` only, so
  the next sync wipes any dotfiles-side edit. Put agent-facing additions in
  `paseo-orchestrate`, and docs for fork features in a fork commit.
  dotfiles pins `maxfangx-v*` tags, so add that commit on top rather than
  amending a tagged one.

## Rules

- Sync commits use the same message in both repos,
  `skills: <skill>: <summary>`, which marks the last sync point.
- `sync` overwrites the destination, so merge changes made on both sides
  by hand first.
- Content from an in-flight lexe branch lands with that branch, and a copy
  on lexe master would become redundant commits when the branch rebases.
  So vendor such content into dotfiles only. To check for it:

  ```sh
  jj log -r 'trunk()..(bookmarks() | working_copies())' \
    .agents/skills/<name>
  ```

- Skills deploy through Home Manager. Run `hms --skip-brew` for skill-only
  changes to avoid unrelated Homebrew upgrades and cleanup.

## Also mirrored: just/workspace/

The script doesn't cover `just/workspace/`, whose copies differ by design:
lexe's is shfmt'd and documented in its README, and dotfiles' runs globally
via `just -g`. Port fixes to both by hand, in each side's style. `just -g`
runs the copy home-manager deployed, so run `hms` before testing it.

## Also mirrored: agent-center and lexe-crm, with lexe-projects

These two skills live in `~/max2022/skills/`, not in dotfiles, and
lexe-projects carries a copy of each in `.agents/skills/`, which is where
my teammates get them. They are synced both ways, by hand, as the script
knows neither repo: after an edit on one side, copy the skill's directory
to the other and commit both under the same title, as in Rules. Mine
deploy from max2022, so run `hms` after. To see whether they have drifted,
against a lexe-projects checkout at master:

```sh
for s in agent-center lexe-crm; do
    diff -r ~/max2022/skills/$s <lexe-projects>/.agents/skills/$s
done
```
