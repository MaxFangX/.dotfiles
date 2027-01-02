{ lib, rustPlatform }:
rustPlatform.buildRustPackage {
  pname = "agent-limits";
  version = (lib.importTOML ./Cargo.toml).package.version;
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [ ./Cargo.toml ./Cargo.lock ./src ];
  };
  cargoLock.lockFile = ./Cargo.lock;
  meta = {
    description = "Show Claude and Codex usage and pick a worker model";
    mainProgram = "agent-limits";
    license = lib.licenses.mit;
    platforms = lib.platforms.unix;
  };
}
