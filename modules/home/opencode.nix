{
  jwilgerInputs,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) system;
  upstream = jwilgerInputs.opencode.packages.${system};
  server = upstream.opencode.override {
    # v2.6.7's checked-in x86_64-linux hash does not match its locked Bun build.
    node_modules = upstream.node_modules_updater.override {
      hash = "sha256-sEpEq1jjM71fbwWG5+zAj7if8V97k7hrPAZiTOAGBcA=";
    };
  };
  opencodeNative = pkgs.stdenv.mkDerivation (finalAttrs: {
    pname = "opencode-native";
    version = "0.1.0-preview.10";

    src = pkgs.fetchurl {
      url = "https://github.com/anomalyco/opencode/releases/download/cli-rs-v${finalAttrs.version}/opencode-native-${finalAttrs.version}-x86_64-unknown-linux-gnu.tar.gz";
      hash = "sha256-y8Gyhp0fmPuNt5ZEjXcbBYVtir3t7svFRe00PXwM8oQ=";
    };

    nativeBuildInputs = [
      pkgs.autoPatchelfHook
      pkgs.makeWrapper
    ];
    dontBuild = true;
    dontStrip = true;

    installPhase = ''
      runHook preInstall
      install -Dm755 opencode-native "$out/bin/opencode-native"
      licensesDir="$out/share/licenses/opencode-native"
      install -Dm644 -t "$licensesDir" LICENSE THIRD-PARTY-NOTICES.txt RUST-LIBRARY-NOTICES.html
      cp -R licenses "$licensesDir/"
      runHook postInstall
    '';

    # The Rust preview ships with a Bun server. Use the matching upstream flake
    # package instead so both components are managed by Nix.
    postFixup = ''
      wrapProgram "$out/bin/opencode-native" \
        --set OPENCODE_TS_BIN ${lib.getExe server} \
        --set OPENCODE_DISABLE_AUTOUPDATE 1
    '';

    doInstallCheck = true;
    installCheckPhase = ''
      runHook preInstallCheck
      test "$(<opencode.version)" = ${lib.escapeShellArg (lib.head (lib.splitString "+" server.version))}
      "$out/bin/opencode-native" --version | grep -F ${lib.escapeShellArg finalAttrs.version}
      runHook postInstallCheck
    '';

    meta = {
      mainProgram = "opencode-native";
      platforms = [ "x86_64-linux" ];
    };
  });
in
{
  home.packages = lib.optional (system == "x86_64-linux") opencodeNative;
}
