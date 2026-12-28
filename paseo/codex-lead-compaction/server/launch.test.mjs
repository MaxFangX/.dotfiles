import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test from "node:test";
import contribute from "../index.server.ts";

let open;
contribute({
  addHook(name, handler) {
    assert.equal(name, "agent.open.before");
    open = handler;
  },
});

const lead = {
  provider: "codex",
  purpose: "interactive",
  background: false,
  labels: {},
};

test("only top-level interactive Codex launches get a wrap", async () => {
  for (const reason of ["create", "resume", "refresh", "import"]) {
    const request = { ...lead, reason };
    const { wrap, ...rest } = await open({ request });
    assert.ok(wrap);
    assert.deepEqual(rest, request);

    for (const patch of [
      { labels: { "paseo.parent-agent-id": "parent" } },
      { background: true },
      { purpose: "history" },
      { provider: "claude" },
      { wrap: ["/existing/wrap"] },
    ]) {
      const result = await open({ request: { ...request, ...patch } });
      assert.equal(result, undefined);
    }
  }
});

test("only codex app-server gets the override, preserving argv", async (t) => {
  const { wrap } = await open({ request: lead });
  const dir = mkdtempSync(join(tmpdir(), "paseo launch-"));
  t.after(() => rmSync(dir, { recursive: true, force: true }));
  for (const name of ["codex", "mcp"]) {
    writeFileSync(join(dir, name), '#!/bin/sh\nprintf "%s\\n" "$@"\n', {
      mode: 0o700,
    });
  }

  function run(command, ...args) {
    const [shell, ...prefix] = wrap;
    return execFileSync(shell, [...prefix, command, ...args], {
      env: { PATH: dir },
      encoding: "utf8",
    }).split("\n").slice(0, -1);
  }

  const args = ["app-server", "--enable", "goals", "a b", "$HOME", ""];
  const expected = ["-c", "model_auto_compact_token_limit=220000", ...args];
  assert.deepEqual(run("codex", ...args), expected);
  assert.deepEqual(run(join(dir, "codex"), ...args), expected);
  assert.deepEqual(run("mcp", ...args), args);
  assert.deepEqual(run("mcp", "/codex:app-server"), ["/codex:app-server"]);
  assert.deepEqual(run("codex", "mcp-server"), ["mcp-server"]);
});
