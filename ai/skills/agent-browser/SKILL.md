---
name: agent-browser
description: >-
  Drive the agent browser for web research, signups, checkout walkthroughs,
  and testing web apps. On headed hosts it is a shared Brave instance on a
  local CDP port that works with the screen locked, or a private headless
  Brave for pages that need no login; on headless hosts each agent gets a
  private headless Chromium. Use when a task needs a real browser. A
  session's main agent uses the `agent-browser` MCP server, and subagents
  use the `agent-browser` CLI with their own named session.
---

# Agent browser

On a headed host (a Mac or Linux laptop), one Brave instance listens on
`127.0.0.1:9222`. Its profile is separate from the human's main one, and
it keeps running while the machine is locked (not asleep). All agents and
the human share its cookies, so a login made in any tab is available in
every tab.

Run `agent-brave` before you use this browser. It is idempotent and returns
once the port answers, launching the browser if needed; a window appearing
on the human's screen is fine. If it fails, say so and hand it to the
human. If it warns that the running browser is out of date, tell the human
rather than restarting it yourself, which would cut off every other agent.

On a headless host (a remote dev box, no display), there is no `agent-brave`
and no shared browser. Instead, both interfaces below launch a private
headless Chromium per session. That suits testing a web app on that box's
own localhost, and basic access to other sites such as docs, but falls
short of most authentication: nothing is shared, so nobody can sign in for
you. Thus a login wall ends the task with a report, and anything that
needs the human's accounts is done from a headed host instead.

## Shared or private

Driving the shared browser moves the human's keyboard focus to its window
while they type in another app. So on a headed host, use the shared browser
only when the page needs one of its logins, or when the human must see the
tab or act in it. For every other page, such as a local dev server, a fake
server, or public docs, use a private headless browser:

```sh
agent-browser-headless --session <name> open http://localhost:3000
```

`agent-browser-headless` is the CLI below with a different browser, so it
takes the same commands and flags. It launches a headless Brave for the
session, with no window and an empty profile. Nothing is signed in there, so
a page that asks for a login belongs in the shared browser. Run every call
of the session through it, and finish with `close`, which quits the
session's browser. The MCP server always drives the shared browser, so the
main agent uses `agent-browser-headless` for these pages too.

## Two interfaces

Both are Vercel's `agent-browser`, and each session gets its own tab.

**MCP server `agent-browser`**. For the main agent of a session, whose
server already has its own session, so start with `open`. Screenshots come
back as images, except very large ones (such as a long full-page capture),
which return only their path. It runs the `core` tool profile: navigation,
snapshots, interaction, waits, reads, screenshots, eval, and tabs. For
anything else (cookies and saved state, network inspection, React tools,
hover and drag), use the CLI below in a session of your own.

**CLI `agent-browser`**. For subagents, or when several agents must browse
at once. The global config already picks the browser (`cdp` and `pinTab`
on headed hosts), so pass only `--session`, on every invocation:

```sh
agent-browser --session <name> open https://example.com
agent-browser --session <name> snapshot -i -c
agent-browser --session <name> click @e5
agent-browser --session <name> fill @e7 "text"
agent-browser --session <name> screenshot /tmp/x.png
agent-browser --session <name> tab close && agent-browser --session <name> close
```

`agent-browser skills get core` prints the version-matched usage guide,
and `--full` adds the command reference. Read it the first time you use
the CLI in a session. In the shared browser, `close` only disconnects the
session and never quits the browser.

## Rules

- Pick a session name nobody else would (task slug plus a short random
  suffix). The usage guide's `session id --scope worktree` recipe returns
  the same id for every agent in a worktree, so ignore it. Pinning doesn't
  stop a session from switching tabs, so never `tab <id>` into a tab you
  did not open.
- Finish with `tab close` then `close` (CLI) or `tab_close` (MCP), so the
  browser does not fill with dead tabs. After that, MCP calls fail with
  `tab_gone` until `tab_new` binds a fresh tab.
- Keep snapshots small: `-i` (interactive only), `-c`, `-d <depth>`,
  `--delta`.
- Login walls, captchas, 2FA: stop, leave the tab open and named in your
  report, and hand it to the human. On a headed host they sign in from the
  same window and the session carries on. Never enter the human's own
  credentials.
- Dismiss any "save login" prompt from the browser or a password manager's
  extension. A password you create goes where the skill that sent you to
  sign up says; if none does, ask the human before you sign up.
- Logging out or clearing cookies in your tab logs out every agent.

## Gotchas

- Start a CLI session with `open`, not `tab new`: on a fresh session,
  `tab new` first binds a blank tab of its own, which `tab close` then
  leaves behind.
- If a site hangs on a long-idle tab, Brave's Memory Saver (Settings >
  System) in this profile is the usual cause.
