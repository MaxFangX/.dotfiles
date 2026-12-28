import type { PluginServerContext } from "@getpaseo/plugin/server";

// Paseo also wraps stdio MCP servers. Check the executable (sh -c's $0)
// and the subcommand before adding the Codex override.
const launch = `
if [ "\${0##*/}" = codex ] && [ "$1" = app-server ]; then
  set -- -c model_auto_compact_token_limit=220000 "$@"
fi
exec "$0" "$@"
`;

export default function contribute(server: PluginServerContext) {
  return server.addHook("agent.open.before", async ({ request }) => {
    if (
      request.provider !== "codex" ||
      request.purpose !== "interactive" ||
      request.background ||
      request.labels["paseo.parent-agent-id"]?.trim() ||
      request.wrap
    ) {
      return;
    }

    return { ...request, wrap: ["/bin/sh", "-c", launch] };
  });
}
