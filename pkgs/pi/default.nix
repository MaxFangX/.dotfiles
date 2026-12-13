# Pi, the coding agent (pi.dev), from its release archive: a binary
# built with bun beside the files it reads at run time.
{
  autoPatchelfHook,
  fetchurl,
  lib,
  libxcb,
  makeBinaryWrapper,
  stdenv,
  versionCheckHook,
}:
let
  hostPlatform = stdenv.hostPlatform;
  sources = lib.importJSON ./sources.json;
  source = sources.${hostPlatform.system};
in
stdenv.mkDerivation {
  pname = "pi";
  inherit (sources) version;

  src = fetchurl {
    inherit (source) url hash;
  };

  sourceRoot = "pi";

  dontBuild = true;
  # Stripping drops the program that bun appends to its runtime.
  dontStrip = true;

  strictDeps = true;
  nativeBuildInputs = [ makeBinaryWrapper ]
    ++ lib.optionals hostPlatform.isLinux [ autoPatchelfHook ];
  # libxcb is for the native module that reads the X11 clipboard.
  buildInputs = lib.optionals hostPlatform.isLinux [
    stdenv.cc.cc.lib
    libxcb
  ];

  # The binary finds its docs, themes and native modules beside itself.
  # It can't update itself in the store, so it doesn't look for updates.
  installPhase = ''
    runHook preInstall
    mkdir -p $out/lib
    cp -r . $out/lib/pi
    makeBinaryWrapper $out/lib/pi/pi $out/bin/pi \
      --set-default PI_SKIP_VERSION_CHECK 1
    runHook postInstall
  '';

  nativeInstallCheckInputs = [ versionCheckHook ];
  versionCheckProgramArg = "--version";
  doInstallCheck = true;

  passthru.updateScript = ./update.sh;

  meta = {
    description = "Pi coding agent CLI";
    homepage = "https://github.com/earendil-works/pi";
    license = lib.licenses.mit;
    mainProgram = "pi";
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
      "aarch64-darwin"
    ];
  };
}
