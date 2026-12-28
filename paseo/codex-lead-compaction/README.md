# Codex lead compaction

At launch, request 220,000 tokens before auto-compaction for interactive
Codex agents without a Paseo parent. This includes standalone chats.
Workers, background helpers and the CLI inherit the Home Manager default
in `home/mods/core.nix`. A change of parent takes effect on the next open.

Codex 0.180.0 caps the limit at 90% of the model window. Both Astra 6.3
and Sol 6.2 have room for the full 220,000 tokens. Recheck the
`-c` override when upgrading Codex. The CLI marks it deprecated.

## Local install

Paseo runs the server hook directly from this directory. It needs no
runtime dependencies. Home Manager registers and enables it on every
machine that imports `home/mods/paseo.nix`. To install it by hand, enable
plugins on the intended daemon and run these commands here using Node 24.

```sh
npm install --ignore-scripts --no-package-lock
npm run typecheck
npm test
paseo plugin install "$PWD"
paseo plugin ls codex-lead-compaction
```

After edits, repeat the checks and run
`paseo plugin reload codex-lead-compaction`. To restore the default on
subsequent launches, run `paseo plugin disable codex-lead-compaction`. The
next activation enables it again, so also set `enabled = false` in
`home/mods/paseo.nix`.
