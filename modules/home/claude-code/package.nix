{ pkgs }:
pkgs.stdenvNoCC.mkDerivation rec {
  pname = "claude-code";
  version = "2.1.345";
  src = pkgs.fetchurl {
    url = "https://downloads.claude.ai/claude-code-releases/${version}/linux-x64/claude";
    hash = "sha256-rnAOjq0MpUYBdxa7B9cIsTZH3mPgy5IY7tFPPsWROdY=";
  };
  nativeBuildInputs = [
    pkgs.autoPatchelfHook
    pkgs.makeWrapper
  ];
  buildInputs = [ pkgs.glibc ];
  dontUnpack = true;
  # The executable carries its JavaScript payload in ELF sections; stripping
  # would discard it.
  dontStrip = true;
  installPhase = ''
    runHook preInstall
    install -Dm755 "$src" "$out/libexec/claude-code/claude"
    # The store copy is immutable and Home Manager owns its version, so the
    # built-in updater and its installation checks must stay off.
    makeWrapper "$out/libexec/claude-code/claude" "$out/bin/claude" \
      --set DISABLE_AUTOUPDATER 1 \
      --set DISABLE_INSTALLATION_CHECKS 1 \
      --prefix PATH : ${
        pkgs.lib.makeBinPath [
          pkgs.bubblewrap
          pkgs.procps
          pkgs.socat
        ]
      }
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    HOME="$TMPDIR" "$out/bin/claude" --version | grep -F "${version} (Claude Code)"
    runHook postInstallCheck
  '';
  meta = {
    description = "Claude Code CLI by Anthropic";
    homepage = "https://code.claude.com/docs";
    license = pkgs.lib.licenses.unfree;
    mainProgram = "claude";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = with pkgs.lib.sourceTypes; [ binaryNativeCode ];
  };
}
