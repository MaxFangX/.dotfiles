---
name: agent-browser
description: >-
  Drive a browser for web research, signups, checkout walkthroughs and
  testing web apps. Use private headless Brave or Chromium for public and
  local pages. On headed hosts, use shared Brave for logins and human
  handoffs. The main agent can use the agent-browser MCP server. Each CLI
  user needs a fresh named session.
---

# Agent browser

## Choose the browser

- **Headed host, public or local page** (including fake servers and docs).
  Use `agent-browser-headless` even as the main agent. It launches private
  headless Brave with an empty profile. Driving shared Brave takes keyboard
  focus away from the human.
- **Headed host, shared login or human interaction**. Run `agent-brave`
  first. It starts Brave if needed and waits for CDP on `127.0.0.1:9222`.
  A window may appear. If startup fails, hand it to the human. Report an
  outdated browser warning without restarting it and cutting everyone off.
  Use MCP or `agent-browser`. Both use this Brave even when the screen is
  locked, provided the machine is awake.
- **Headless host** (no display). Use MCP or `agent-browser`. Each session
  launches private headless Chromium. There is no shared browser or
  `agent-brave`. Report login walls and move account work to a headed host.

Shared Brave has a separate profile from the human's main browser. The human
and all agents in shared Brave share cookies. Logging out or clearing cookies
can log everyone out.

## Start a session

**MCP**. The main agent's server already has a session. Leave the session
argument unset and start with `open`. Its `core` tools cover navigation,
snapshots, interaction, waits, reads, screenshots, eval and tabs. Large
screenshots may return only a path. Use a separate CLI session for other
features such as hover, drag, network inspection and saved state.

**CLI**. Subagents and concurrent users each need their own name. Pick it
once per run and keep the same command and `--session` on every call,
including cleanup. Use only letters, digits, hyphens and underscores.
A `mktemp` basename can contain dots. Avoid the default session and
`session id --scope worktree`, which other agents can share. Never reuse
an MCP session from the CLI. A CLI version mismatch can restart the
session's daemon without asking.

In Bash or Zsh, run the following in one shell for private Brave. If you
use separate shells, save the generated name and pass it to each call.

```sh
name="check-$$-$RANDOM"
agent-browser-headless --session "$name" open
agent-browser-headless --session "$name" set viewport 1280 720 1
agent-browser-headless --session "$name" open http://localhost:3000
agent-browser-headless --session "$name" snapshot -i -c
agent-browser-headless --session "$name" screenshot
agent-browser-headless --session "$name" close
```

For shared Brave or private Chromium use `agent-browser --session "$name"`.
Start with `open` or `open <url>`. Starting with `tab new` can leave an
extra blank tab behind.

Read `agent-browser skills get core` on first CLI use. Add `--full` for the
command reference. Follow the local session and cleanup rules here.

## Stay on your own tab

- The headed host config sets CDP and `pinTab` for shared Brave. Keep the
  default namespace there so sessions can see each other's pins.
- In shared Brave, ignore "New tab ... Switch to it" suggestions. A tab
  can belong to someone else even if the notice follows your click.
  Pinning still allows explicit switches. Only switch to or close a tab you
  opened and can identify. Never act on a tab ID from a notice alone.
- After a tab change, check `get url` and take a fresh snapshot only if
  the URL is expected. On an unexpected tab, `tab_locked` or a daemon
  version mismatch, stop and report it. Skip cleanup for the suspect
  session. Never close another session to release a pin.
- For `tab_gone` in your own pinned session, bind a fresh tab with
  `tab new` (MCP `tab_new`) and navigate again. Start the next CLI run with
  a new name. Old bindings can outlive `close`.
- If a private page needs a login, stop and use shared Brave on a headed
  host when authorized. For a login wall, captcha or 2FA there, leave the tab
  open. Identify it for the human so they can sign in and you can resume.
  Never enter the human's own credentials. Dismiss save-login prompts.
  Store any password you create as directed by the signup skill. If it
  gives no destination, ask before signing up.

## Finish

- **Private browser** (either host, CLI or MCP). Use `close` alone. It
  quits your browser. `tab close` fails on the last tab.
- **Shared Brave**. Close your own finished tab with `tab close` (MCP
  `tab_close`). If the last tab cannot be closed, leave it. On the CLI,
  still run `close` to disconnect. Shared Brave keeps running.

Never use `close --all`. It can end other agents' sessions.

## CLI gotchas

- `--config` takes a filename. For an empty config, run
  `printf '{}\n' > browser.json` in a fresh scratch directory and pass
  `--config ./browser.json` on each call from that directory. This replaces
  config discovery, including the shared CDP and pin settings.
  `agent-browser-headless` already supplies its own file.
- Pass launch arguments as `--args VALUE`, with a space. `--timeout` is
  command-specific. Don't put it before `open`.
- After an `open` timeout, check `get url` in your session before retrying.
  If the expected page loaded, wait for its UI with a selector such as
  `wait '#form' --state visible`. For a closing overlay use
  `wait '#picker' --state hidden`. Unrelated animations can run forever.
- `wait --text` can miss submit input values and `find text` can miss labels
  split across nodes. Try `wait 'input[type=submit]' --state visible` or
  scope `snapshot -i -c -s '#form'` to the visible container and click a
  fresh ref like `click @e5`. Check for hidden duplicates and verify the
  result of `fill` on prefilled fields. Use `-d <depth>` or `--delta` to
  limit snapshot size.
- On Mac, resizing at device pixel ratio 2 can tile the screenshot or clip
  icons. Set the final viewport before navigation as above. Inspect the
  pixels, including the edges. If needed, recapture at scale 1 and report
  the scale used.
- If a long-idle Brave tab hangs, check for Memory Saver under Settings >
  System in that profile.
