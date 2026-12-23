{ lib, rustPlatform }:
rustPlatform.buildRustPackage {
  pname = "agent-hooks";
  version = (lib.importTOML ./Cargo.toml).package.version;
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [ ./Cargo.toml ./Cargo.lock ./src ];
  };
  cargoLock.lockFile = ./Cargo.lock;
  meta = {
    description = "Claude Code and Codex hooks that batch reads";
    mainProgram = "agent-hooks";
    license = lib.licenses.mit;
    platforms = lib.platforms.unix;
  };
}
