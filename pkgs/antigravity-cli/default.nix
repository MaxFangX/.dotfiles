# Google's Antigravity terminal agent, `agy`. Adapted from phlip9's
# dotfiles. Update with `./pkgs/antigravity-cli/update.sh`
{
  lib,
  stdenvNoCC,
  fetchurl,
  makeBinaryWrapper,
  autoPatchelfHook,
  ripgrep,
  versionCheckHook,
}:
let
  stdenv = stdenvNoCC;
  manifest = lib.importJSON ./manifest.json;
  # nix system -> upstream manifest platform key
  platformKey =
    {
      "aarch64-darwin" = "darwin-arm";
      "x86_64-linux" = "linux-x64";
    }
    .${stdenv.hostPlatform.system};
  platformManifestEntry =
    manifest.platforms.${platformKey};

  # Passed as `--settings`, which overlays settings.json for the session.
  settings = {
    # The alternate screen breaks terminal scrollback, so run the TUI
    # inline.
    altScreenMode = "never";
  };
in
stdenv.mkDerivation {
  pname = "antigravity-cli";
  inherit (manifest) version;

  src = fetchurl {
    inherit (platformManifestEntry) url sha512;
  };

  # The tarball holds a single top-level `antigravity` binary.
  sourceRoot = ".";

  dontConfigure = true;
  dontBuild = true;

  strictDeps = true;
  nativeBuildInputs =
    [ makeBinaryWrapper ]
    ++ lib.optionals stdenv.hostPlatform.isElf [
      autoPatchelfHook
    ];

  # - Nix manages updates, so the background self-updater is off.
  #   Upstream honors only `true` here, not `1`.
  # - Use nixpkgs `rg`, not the embedded `rg`, which agy would extract
  #   into ~/.cache and exec from there.
  # - A user-supplied `--settings` replaces these settings entirely.
  installPhase = ''
    runHook preInstall

    install -Dm 755 antigravity $out/bin/agy

    wrapProgram $out/bin/agy \
      --set AGY_CLI_DISABLE_AUTO_UPDATE true \
      --set ANTIGRAVITY_DISABLE_EMBEDDED_RIPGREP true \
      --prefix PATH : ${lib.makeBinPath [ ripgrep ]} \
      --add-flag --settings \
      --add-flag ${lib.escapeShellArg (builtins.toJSON settings)}

    runHook postInstall
  '';

  doInstallCheck = true;
  nativeInstallCheckInputs = [ versionCheckHook ];

  passthru = {
    inherit settings;
    updateScript = ./update.sh;
  };

  meta = {
    description = "Google Antigravity terminal agent CLI";
    homepage = "https://antigravity.google";
    changelog = "https://antigravity.google/changelog";
    license = lib.licenses.unfree;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    mainProgram = "agy";
    platforms = [
      "x86_64-linux"
      "aarch64-darwin"
    ];
  };
}
