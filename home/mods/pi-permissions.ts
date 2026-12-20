// Asks before each tool call that can change something, as Claude Code's
// default mode does. Pi itself asks for nothing. `/permissions` switches
// between asking and allowing every call. Each Pi process starts in the
// mode `--allow-tools` sets, asking unless it is given.
//
// In Paseo, which runs Pi in RPC mode, a question here reaches the app as
// a permission request. Print and JSON modes can't ask, so there a call
// that needs approval is blocked unless `--allow-tools` is given.

import type { ExtensionAPI } from "@earendil-works/pi-coding-agent";

// Built-in tools that only read.
const READ_ONLY = new Set(["read", "grep", "find", "ls"]);

const ALLOW = "Yes";
const ALLOW_ALL = "Yes, and stop asking";
const DENY = "No";

export default function (pi: ExtensionAPI) {
  pi.registerFlag("allow-tools", {
    description: "Run every tool call without asking",
    type: "boolean",
    default: false,
  });

  let asking = true;

  const showMode = (ctx: { hasUI: boolean; ui: any }) => {
    if (ctx.hasUI) {
      ctx.ui.setStatus("permissions", asking ? undefined : "tools: allowed");
    }
  };

  pi.on("session_start", async (_event, ctx) => {
    asking = !pi.getFlag("allow-tools");
    showMode(ctx);
  });

  pi.registerCommand("permissions", {
    description: "Ask before tool calls (ask) or allow them all (allow)",
    getArgumentCompletions: (prefix: string) =>
      ["ask", "allow"]
        .filter((value) => value.startsWith(prefix))
        .map((value) => ({ value, label: value })),
    handler: async (args, ctx) => {
      const arg = args.trim();
      if (arg !== "" && arg !== "ask" && arg !== "allow") {
        ctx.ui.notify("Usage: /permissions [ask|allow]", "error");
        return;
      }
      asking = arg === "" ? !asking : arg === "ask";
      showMode(ctx);
      ctx.ui.notify(
        asking
          ? "Asking before tool calls that can change something."
          : "Allowing every tool call without asking.",
        "info",
      );
    },
  });

  pi.on("tool_call", async (event, ctx) => {
    if (!asking || READ_ONLY.has(event.toolName)) return undefined;
    const tool = pi.getAllTools().find((t) => t.name === event.toolName);
    if (tool?.annotations?.readOnlyHint === true) return undefined;

    if (!ctx.hasUI) {
      return {
        block: true,
        reason:
          `${event.toolName} needs approval, and this mode can't ask. ` +
          "Run Pi with --allow-tools to allow every call.",
      };
    }

    const input =
      event.toolName === "bash"
        ? String((event.input as { command?: unknown }).command ?? "")
        : JSON.stringify(event.input, null, 2);
    const choice = await ctx.ui.select(
      `Allow ${event.toolName}?\n\n${input}`,
      [ALLOW, ALLOW_ALL, DENY],
    );
    if (choice === ALLOW_ALL) {
      asking = false;
      showMode(ctx);
    }
    if (choice === ALLOW || choice === ALLOW_ALL) return undefined;
    return { block: true, reason: `The user did not allow ${event.toolName}.` };
  });
}
