{
  config,
  lib,
  pkgs,
  ...
}:
let
  chatgpt = pkgs.stdenv.mkDerivation rec {
    pname = "chatgpt";
    version = "26.1218.151242";

    src = pkgs.fetchurl {
      # The versioned pool path is immutable; the `latest` alias is replaced on
      # every release, which made each older pin unbuildable from source.
      url = "https://persistent.oaistatic.com/codex-app-prod/linux/deb/pool/main/c/chatgpt/chatgpt_${version}_amd64.deb";
      hash = "sha256-NRQA3yY88sfuNZC4qz+c8Nu9gbzc9mUGlEERRDm13Nk=";
    };

    nativeBuildInputs = with pkgs; [
      asar
      autoPatchelfHook
      dpkg
      makeWrapper
      python3
    ];

    buildInputs = with pkgs; [
      alsa-lib
      at-spi2-atk
      at-spi2-core
      cairo
      cups
      dbus
      expat
      gdk-pixbuf
      glib
      gtk3
      libdrm
      libgbm
      libnotify
      libusb1
      libxkbcommon
      mesa
      nspr
      nss
      pango
      systemd
      tpm2-tss
      libx11
      libxscrnsaver
      libxcomposite
      libxdamage
      libxext
      libxfixes
      libxrandr
      libxcb
    ];

    autoPatchelfIgnoreMissingDeps = [
      "libQt5Core.so.5"
      "libQt5Gui.so.5"
      "libQt5Widgets.so.5"
      "libQt6Core.so.6"
      "libQt6Gui.so.6"
      "libQt6Widgets.so.6"
      "libc.musl-x86_64.so.1"
    ];

    runtimeDependencies = with pkgs; [
      libGL
      libva
      pipewire
      stdenv.cc.cc.lib
      wayland
    ];

    unpackPhase = ''
      runHook preUnpack
      dpkg-deb -x "$src" .
      runHook postUnpack
    '';

    installPhase = ''
      runHook preInstall

      mkdir -p "$out/bin" "$out/lib" "$out/share"
      cp -r usr/lib/chatgpt "$out/lib/"
      cp -r usr/share/* "$out/share/"

      asar extract "$out/lib/chatgpt/resources/app.asar" app
      # Upstream changes its minified source with every release; the patches
      # and their release-tolerant matching live in the script and its tests.
      python3 ${../../../scripts/patch-chatgpt-app} --app app
      asar pack app "$out/lib/chatgpt/resources/app.asar"

      makeWrapper "$out/lib/chatgpt/ChatGPT" "$out/bin/chatgpt" \
        --set CODEX_ELECTRON_USER_DATA_PATH "${config.xdg.configHome}/ChatGPT" \
        --add-flags "--user-data-dir=${lib.escapeShellArg "${config.xdg.configHome}/ChatGPT"}" \
        --prefix LD_LIBRARY_PATH : "${lib.makeLibraryPath runtimeDependencies}" \
        --add-flags "\''${NIXOS_OZONE_WL:+\''${WAYLAND_DISPLAY:+--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations}}"

      substituteInPlace "$out/share/applications/chatgpt.desktop" \
        --replace-fail "Exec=chatgpt %U" "Exec=$out/bin/chatgpt %U"

      runHook postInstall
    '';

    meta = {
      description = "ChatGPT desktop app by OpenAI";
      homepage = "https://chatgpt.com/download/";
      license = lib.licenses.unfree;
      mainProgram = "chatgpt";
      platforms = [ "x86_64-linux" ];
      sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
    };
  };
in
{
  home.packages = [ chatgpt ];
}
