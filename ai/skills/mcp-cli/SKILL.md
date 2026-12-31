---
name: mcp-cli
description: >-
  Call an MCP tool from the shell using an existing Claude Code or Codex
  server configuration. Use for an on-demand server or a shell workflow.
  Prefer a connected native tool when the current session supports the call.
---

# mcp-cli

If your session already has the server's tool, call that tool directly.
Otherwise, or in a shell workflow, call the server with `mcp-cli`. Choose
the harness where the server is configured for the intended account. Your
session's tool restrictions and write permissions apply either way.

```sh
printf '%s\n' '{"key": "value"}' | mcp-cli --harness claude SERVER TOOL
printf '%s\n' '{"key": "value"}' | mcp-cli --harness codex SERVER TOOL
```

Use `--harness claude` for a server configured in Claude Code, including
an on-demand server called from Codex. Use `--harness codex` for a server
configured in Codex. A native Codex connector may have no corresponding
shell server entry.

Without `--harness`, `mcp-cli` uses the session marker (`CLAUDECODE` or
`CODEX_THREAD_ID`) when exactly one is set. Otherwise it uses
`MCP_CLI_DEFAULT_HARNESS` if set. A server missing from the selected
harness is an error. With no selection, it searches both and requires an
explicit choice when both define the name.

- `SERVER` is the configured name, as in `claude mcp list` or Codex's
  `mcp_servers` table. `TOOL` is the bare name without `mcp__<server>__`.
- Pass one JSON object on stdin. Use `< /dev/null` when the tool takes no
  arguments.
- Stdout contains the tool payload. For large results, redirect it to a
  file and read only the needed fields or passages. Exit 1 reports the
  error on stderr. `-v` also passes through the server's stderr.
- `mcp-cli` supports `tools/call`. Get tool names and parameters from
  the server's skill or tool reference, such as `tools.md`.
- For OAuth servers, `mcp-cli` uses the selected harness's saved session
  and may refresh its credentials. If sign-in is required, ask the user
  to sign in through that harness for the intended account.
