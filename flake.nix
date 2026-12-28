{
  description = "John Wilger's shared Home Manager configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-small.url = "github:NixOS/nixpkgs/nixos-unstable-small";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    catppuccin.url = "github:catppuccin/nix";
    catppuccin-starship = {
      url = "github:catppuccin/starship";
      flake = false;
    };
    lanyard = {
      url = "github:jwilger/lanyard-ssh-agent/v1.0.0";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    noctalia.url = "github:noctalia-dev/noctalia/cachix";
    noctalia-plugins = {
      # Pin community plugins alongside the Noctalia shell update.
      url = "github:noctalia-dev/community-plugins/bb30b4a5b634c8a8dfea01a05e8d8f9389254236";
      flake = false;
    };
    opencode.url = "github:anomalyco/opencode/v2.6.7";
    rex-rune.url = "github:shuv1337/rex-rune/v0.24.0";
    zjstatus.url = "github:dj95/zjstatus/v0.25.0";
  };

  outputs =
    inputs@{
      catppuccin,
      home-manager,
      nixpkgs,
      self,
      ...
    }:
    let
      system = "x86_64-linux";
      pkgs = import nixpkgs {
        inherit system;
        config.allowUnfree = true;
      };
      hyprlandPointerAdapter = pkgs.stdenv.mkDerivation {
        pname = "hyprland-pointer-adapter";
        version = "0.1.0";
        src = ./.;
        nativeBuildInputs = [
          pkgs.makeWrapper
          pkgs.pkg-config
          pkgs.wayland-scanner
        ];
        buildInputs = [ pkgs.wayland ];
        dontConfigure = true;
        buildPhase = ''
          runHook preBuild
          protocol=${pkgs.wlr-protocols}/share/wlr-protocols/unstable/wlr-virtual-pointer-unstable-v1.xml
          wayland-scanner client-header "$protocol" wlr-virtual-pointer-unstable-v1-client-protocol.h
          wayland-scanner private-code "$protocol" wlr-virtual-pointer-unstable-v1-protocol.c
          $CC $NIX_CFLAGS_COMPILE -I. -std=c11 -Wall -Wextra -Werror \
            -o hyprland-pointer-adapter-helper \
            src/hyprland-pointer-adapter-helper.c \
            wlr-virtual-pointer-unstable-v1-protocol.c \
            $(pkg-config --cflags --libs wayland-client)
          runHook postBuild
        '';
        installPhase = ''
          runHook preInstall
          install -Dm500 hyprland-pointer-adapter-helper \
            "$out/libexec/hyprland-pointer-adapter-helper"
          install -Dm400 scripts/hyprland-pointer-adapter.py \
            "$out/libexec/hyprland-pointer-adapter.py"
          makeWrapper ${pkgs.python3}/bin/python3 "$out/bin/hyprland-pointer-adapter" \
            --add-flags "$out/libexec/hyprland-pointer-adapter.py" \
            --set HYPRLAND_POINTER_HELPER "$out/libexec/hyprland-pointer-adapter-helper" \
            --prefix PATH : ${pkgs.lib.makeBinPath [ pkgs.grim ]}
          runHook postInstall
        '';
      };
      # Desktop apps are defined inside their Home Manager modules; expose the
      # exact package a host installs so updaters build what machines will run.
      homePackage =
        pname:
        let
          matches = builtins.filter (
            package: (package.pname or null) == pname
          ) self.homeConfigurations."jwilger@jwilger-t14".config.home.packages;
        in
        assert builtins.length matches == 1;
        builtins.head matches;
      mkHome =
        hostProfile:
        home-manager.lib.homeManagerConfiguration {
          inherit pkgs;
          extraSpecialArgs = { inherit inputs; };
          modules = [
            self.homeModules.jwilger
            {
              jwilger.hostProfile = hostProfile;
              home = {
                username = "jwilger";
                homeDirectory = "/home/jwilger";
                packages = pkgs.lib.optionals (hostProfile == "jwilger-t14") [
                  hyprlandPointerAdapter
                ];
              };
            }
          ];
        };
    in
    {
      homeModules = {
        jwilger = {
          imports = [
            inputs.catppuccin.homeModules.catppuccin
            ./modules/home
          ];
          _module.args.jwilgerInputs = inputs;
        };
        default = self.homeModules.jwilger;
      };

      homeConfigurations = {
        "jwilger@jwilger-t14" = mkHome "jwilger-t14";
      };

      packages.${system} = {
        hyprland-pointer-adapter = hyprlandPointerAdapter;
        codex = self.homeConfigurations."jwilger@jwilger-t14".config.programs.codex.package;
        claude-code = self.homeConfigurations."jwilger@jwilger-t14".config.jwilger.claudeCode.package;
        chatgpt = homePackage "chatgpt";
        claude-desktop = homePackage "claude-desktop";
        opencode-native = homePackage "opencode-native";
        rex-rune = homePackage "rex-rune";
      };

      checks.${system} = {
        claude-desktop-gpu-off =
          pkgs.runCommand "check-claude-desktop-gpu-off"
            {
              launcher = "${self.packages.${system}.claude-desktop}/bin/claude-desktop";
            }
            ''
              grep -q -- '--disable-gpu' "$launcher"
              touch "$out"
            '';
        t14-audio =
          let
            files = host: self.homeConfigurations."jwilger@${host}".config.xdg.configFile;
            key = "wireplumber/wireplumber.conf.d/60-t14-desk-audio.conf";
          in
          assert (files "jwilger-t14").${key}.enable;
          pkgs.runCommand "check-t14-audio"
            {
              nativeBuildInputs = [
                pkgs.gobject-introspection
                (pkgs.python3.withPackages (ps: [ ps.pygobject3 ]))
              ];
              buildInputs = [ pkgs.wireplumber ];
              T14_AUDIO_CONF = (files "jwilger-t14").${key}.source;
            }
            ''
              python3 ${./tests/test_t14_audio.py} -v
              touch "$out"
            '';
        obs-podcast =
          pkgs.runCommand "check-obs-podcast"
            {
              OBS_PODCAST_SOURCE = ./modules/home/desktop/obs-podcast.py;
            }
            ''
              export PYTHONDONTWRITEBYTECODE=1
              ${pkgs.python3}/bin/python3 ${./tests/test_obs_podcast.py} -v
              touch "$out"
            '';
        obsbot-tracking-resume =
          pkgs.runCommand "check-obsbot-tracking-resume"
            {
              nativeBuildInputs = [ pkgs.python3 ];
              OBSBOT_TRACKING_SOURCE = ./modules/home/desktop/obsbot-tracking.py;
            }
            ''
              export PYTHONDONTWRITEBYTECODE=1
              python3 ${./tests/test_obsbot_tracking.py} -v
              touch "$out"
            '';
        tmux-clipboard =
          let
            homeConfig = self.homeConfigurations."jwilger@jwilger-t14".config;
          in
          pkgs.runCommand "check-tmux-clipboard"
            {
              nativeBuildInputs = [
                pkgs.tmux
                pkgs.python3
                pkgs.coreutils
                pkgs.bash
                pkgs.helix
                pkgs.lazygit
                pkgs.git
                pkgs.delta
              ];
              TMUX_CLIPBOARD_CONFIG = homeConfig.xdg.configFile."tmux/tmux.conf".source;
              HELIX_CLIPBOARD_CONFIG = homeConfig.xdg.configFile."helix/config.toml".source;
              LAZYGIT_CLIPBOARD_CONFIG =
                homeConfig.home.file."${homeConfig.xdg.configHome}/lazygit/config.yml".source;
            }
            ''
              export PYTHONDONTWRITEBYTECODE=1
              # Upstream tmux plugins use /usr/bin/env bash, absent in the sandbox.
              # Use the same interpreter explicitly; retain every generated command.
              sed -E 's@^run-shell (/nix/store/.*[.]tmux)$@run-shell "${pkgs.bash}/bin/bash \1"@' \
                "$TMUX_CLIPBOARD_CONFIG" > tmux-test.conf
              export TMUX_CLIPBOARD_CONFIG="$PWD/tmux-test.conf"
              ${pkgs.python3}/bin/python3 ${./tests/test_tmux_clipboard.py} -v
              touch "$out"
            '';
        hyprland-pointer-adapter =
          pkgs.runCommand "check-hyprland-pointer-adapter"
            {
              nativeBuildInputs = [
                pkgs.pkg-config
                pkgs.python3
                pkgs.stdenv.cc
                pkgs.wayland-scanner
              ];
              buildInputs = [ pkgs.wayland ];
            }
            ''
              export PYTHONDONTWRITEBYTECODE=1
              ${pkgs.python3}/bin/python3 -m unittest discover -s ${./.}/tests -p 'test_hyprland_pointer_adapter.py'

              protocol=${pkgs.wlr-protocols}/share/wlr-protocols/unstable/wlr-virtual-pointer-unstable-v1.xml
              wayland-scanner client-header "$protocol" wlr-virtual-pointer-unstable-v1-client-protocol.h
              wayland-scanner private-code "$protocol" wlr-virtual-pointer-unstable-v1-protocol.c
              $CC $NIX_CFLAGS_COMPILE -I. -std=c11 -Wall -Wextra -Werror -Wno-unused-function \
                -DPOINTER_HELPER_UNIT_TEST \
                -o pointer-helper-unit \
                ${./.}/src/hyprland-pointer-adapter-helper.c \
                wlr-virtual-pointer-unstable-v1-protocol.c \
                $(pkg-config --cflags --libs wayland-client)
              ./pointer-helper-unit
              test -x ${hyprlandPointerAdapter}/bin/hyprland-pointer-adapter
              test -x ${hyprlandPointerAdapter}/libexec/hyprland-pointer-adapter-helper
              test ! -e ${hyprlandPointerAdapter}/bin/hyprland-pointer-adapter-helper
              touch "$out"
            '';
        hyprland-control-probe = pkgs.runCommand "check-hyprland-control-probe" { } ''
          export PYTHONDONTWRITEBYTECODE=1
          ${pkgs.python3}/bin/python3 -m unittest discover -s ${./.}/tests -p 'test_hyprland_control_probe.py'
          touch "$out"
        '';
        chatgpt-executor =
          pkgs.runCommand "check-chatgpt-executor" { nativeBuildInputs = [ pkgs.nodejs_22 ]; }
            ''
              export PYTHONDONTWRITEBYTECODE=1
              ${pkgs.python3}/bin/python3 -m unittest discover -s ${./.}/tests -p 'test_chatgpt_app_patch.py'
              touch "$out"
            '';
        pin-updaters = pkgs.runCommand "check-pin-updaters" { } ''
          export PYTHONDONTWRITEBYTECODE=1
          ${pkgs.python3}/bin/python3 -m unittest discover -s ${./.}/tests -p 'test_pin_updaters.py'
          touch "$out"
        '';
        home-auto-apply = pkgs.runCommand "check-home-auto-apply" { nativeBuildInputs = [ pkgs.git ]; } ''
          export PYTHONDONTWRITEBYTECODE=1
          ${pkgs.python3}/bin/python3 -m unittest discover -s ${./.}/tests -p 'test_home_auto_apply.py'
          touch "$out"
        '';
        codex-configuration =
          let
            python = pkgs.python312.withPackages (p: [
              p.tomlkit
              p.ruamel-yaml
            ]);
          in
          pkgs.runCommand "check-codex-configuration" { } ''
            export PYTHONDONTWRITEBYTECODE=1
            ${python}/bin/python3 -m unittest discover -s ${./.}/tests -p 'test_codex_*.py'
            touch "$out"
          '';
        claude-code-statusline =
          let
            claudeCode = self.homeConfigurations."jwilger@jwilger-t14".config.jwilger.claudeCode;
            statusLine = pkgs.lib.getExe claudeCode.statusLine;
          in
          pkgs.runCommand "check-claude-code-statusline"
            {
              nativeBuildInputs = [
                pkgs.coreutils
                pkgs.git
                pkgs.jq
              ];
            }
            ''
              export HOME="$TMPDIR/home" TZ=UTC
              mkdir -p "$HOME/repo"
              git -C "$HOME/repo" init -q -b feature/statusline
              plain() { sed 's/\x1b\[[0-9;]*m//g'; }

              # Every field present: two rows, threshold colours, local resets.
              full="$(${statusLine} <<JSON | plain
              {"workspace":{"current_dir":"$HOME/repo"},"model":{"display_name":"Opus"},
               "context_window":{"used_percentage":42.6},"cost":{"total_cost_usd":1.23456},
               "rate_limits":{"five_hour":{"used_percentage":63.2,"resets_at":1767225600},
                              "seven_day":{"used_percentage":88,"resets_at":1767225600},
                              "spend_limit":{"used_percentage":62.8,"resets_at":1767225600,
                                             "used_usd":314.12,"limit_usd":500}}}
              JSON
              )"
              test "$(sed -n 1p <<<"$full")" = "$(printf '\356\227\276 ~/repo \357\214\223 \342\236\234 \356\234\245 feature/statusline')"
              test "$(sed -n 2p <<<"$full")" = 'Opus ctx 43% $1.23 5h 63% (00:00) 7d 88% (Thu 00:00) $314/$500 63% (Jan 01)'
              colours="$(${statusLine} <<<'{"context_window":{"used_percentage":49.4},
                "rate_limits":{"five_hour":{"used_percentage":50},"seven_day":{"used_percentage":80}}}')"
              grep -Fq "$(printf '\033[38;2;166;227;161m49%%')" <<<"$colours"
              grep -Fq "$(printf '\033[38;2;249;226;175m50%%')" <<<"$colours"
              grep -Fq "$(printf '\033[38;2;243;139;168m80%%')" <<<"$colours"

              # Absent or null fields drop their segment; a real 0% still shows.
              test "$(${statusLine} <<<'{"workspace":{"current_dir":"/tmp"},"rate_limits":null}' | plain)" \
                = "$(printf '\356\227\276 /tmp \357\214\223 \342\236\234')"
              test "$(${statusLine} <<<'{"context_window":{"used_percentage":0}}' | plain | sed -n 2p)" = 'ctx 0%'
              ${statusLine} <<<'not json' > /dev/null

              # Activation merges statusLine and keeps every other key and the mode.
              settings="$HOME/.claude/settings.json"
              mkdir -p "$HOME/.claude"
              printf '{"model":"opus","hooks":{"Stop":[]},"statusLine":{"type":"command","command":"old"}}' > "$settings"
              chmod 600 "$settings"
              ${pkgs.lib.getExe claudeCode.applySettings}
              test "$(jq -c 'del(.statusLine)' "$settings")" = '{"model":"opus","hooks":{"Stop":[]}}'
              test "$(jq -r .statusLine.type "$settings")" = command
              test "$(jq -r .statusLine.command "$settings")" = ${pkgs.lib.escapeShellArg statusLine}
              test "$(stat -c %a "$settings")" = 600
              touch -d @0 "$settings"
              ${pkgs.lib.getExe claudeCode.applySettings}
              test "$(stat -c %Y "$settings")" = 0
              rm "$settings"
              ${pkgs.lib.getExe claudeCode.applySettings}
              test "$(jq -r .statusLine.command "$settings")" = ${pkgs.lib.escapeShellArg statusLine}
              test "$(stat -c %a "$settings")" = 600
              touch "$out"
            '';
        jwilger-t14 = self.homeConfigurations."jwilger@jwilger-t14".activationPackage;
        hindsight-integration =
          pkgs.runCommand "check-hindsight-integration" { nativeBuildInputs = [ pkgs.jq ]; }
            ''
              for profile in jwilger-t14; do
                homeFiles="${self.homeConfigurations."jwilger@jwilger-t14".activationPackage}/home-files"

                jq -e '
                  .serverMode == "self-hosted" and
                  .harness == "codex" and
                  .apiUrl == "http://127.0.0.1:9077" and
                  .bankIdTemplate == "coding-agent::{gitProject}" and
                  .retainSessions == true and
                  .autoInject == "reflect" and
                  (has("autoReflect") | not) and
                  .gitIngest == "message" and
                  .autoUpdate == false and
                  .harnesses.codex.autoInject == "pages" and
                  .harnesses.codex.pageSearchLimit == 3 and
                  .harnesses.codex.pageRefreshEveryTurns == 10 and
                  .harnesses.pi.autoInject == "pages" and
                  .harnesses.pi.pageSearchLimit == 3 and
                  .harnesses.pi.pageRefreshEveryTurns == 10
                ' "$homeFiles/.hindsight/coding-agent.json" >/dev/null
                jq -e '.serverMode == "daemon" and .apiPort == 9077' \
                  "$homeFiles/.hindsight/daemon.json" >/dev/null
                # Exercise the generated shell environment, not its formatting.
                (
                  # A previous daemon profile can contain paid per-operation routes.
                  for operation in RETAIN REFLECT CONSOLIDATION MENTAL_MODEL_REFRESH; do
                    for field in PROVIDER MODEL BASE_URL API_KEY; do
                      export "HINDSIGHT_API_''${operation}_LLM_''${field}=stale-profile-value"
                    done
                  done
                  export HINDSIGHT_API_LLM_OLLAMA_NUM_CTX=32768
                  sed "s|/run/secrets/splash-token|$PWD/test-token|g" "$homeFiles/.hindsight/openai.env" > test-env
                  : > test-token
                  if source test-env; then exit 1; fi
                  echo test-only > test-token
                  source test-env
                  test -z "''${HINDSIGHT_API_LLM_OLLAMA_NUM_CTX+x}"
                  test "$HINDSIGHT_API_LLM_API_KEY" = test-only
                  test "$HINDSIGHT_API_LLM_MAX_CONCURRENT" = 1
                  test "$HINDSIGHT_API_LLM_TIMEOUT" = 600
                  test "$HINDSIGHT_API_RETAIN_LLM_REASONING_EFFORT" = low
                  test "$HINDSIGHT_API_CONSOLIDATION_LLM_REASONING_EFFORT" = low
                  for operation in RETAIN REFLECT CONSOLIDATION MENTAL_MODEL_REFRESH; do
                    provider="HINDSIGHT_API_''${operation}_LLM_PROVIDER"
                    model="HINDSIGHT_API_''${operation}_LLM_MODEL"
                    base_url="HINDSIGHT_API_''${operation}_LLM_BASE_URL"
                    api_key="HINDSIGHT_API_''${operation}_LLM_API_KEY"
                    test "''${!provider}" = openai
                    test "''${!model}" = qwen4-unbound
                    test "''${!base_url}" = https://jwilger-mbp-m4.pintail-armadillo.ts.net/v1
                    test "''${!api_key}" = test-only
                  done
                  test "$HINDSIGHT_API_LLM_PROVIDER" = openai
                  test "$HINDSIGHT_API_LLM_MODEL" = qwen4-unbound
                  test "$HINDSIGHT_API_LLM_BASE_URL" = https://jwilger-mbp-m4.pintail-armadillo.ts.net/v1
                  # Hindsight validates the coding-agent strategy chunk size against this limit.
                  test "$HINDSIGHT_API_RETAIN_MAX_COMPLETION_TOKENS" -gt 12000
                  test "$HINDSIGHT_API_RETAIN_MAX_COMPLETION_TOKENS" = 16384
                  test "$HINDSIGHT_API_EMBEDDINGS_PROVIDER" = openai
                  test "$HINDSIGHT_API_EMBEDDINGS_OPENAI_BASE_URL" = http://127.0.0.1:11435/v1
                  test "$HINDSIGHT_API_EMBEDDINGS_OPENAI_MODEL" = qwen3-embedding:0.6b
                  test "$HINDSIGHT_API_EMBEDDINGS_OPENAI_API_KEY" = ollama
                  test "$HINDSIGHT_API_EMBEDDINGS_OPENAI_DIMENSIONS" = 1024
                  test "$HINDSIGHT_API_RERANKER_PROVIDER" = rrf
                  case "$HINDSIGHT_EMBED_API_DATABASE_URL" in
                    postgresql://*/hindsight\?host=*\&port=5436) ;;
                    *) exit 1 ;;
                  esac
                )

                units="$homeFiles/.config/systemd/user"
                embeddings="$units/hindsight-embeddings.service"
                daemon="$units/hindsight-daemon-start.service"
                grep -Fq 'OLLAMA_HOST=127.0.0.1:11435' "$embeddings"
                grep -Fq 'OLLAMA_NO_CLOUD=1' "$embeddings"
                grep -Fq 'ExecStartPre=' "$embeddings"
                grep -Fq 'ExecStartPost=' "$embeddings"
                grep -Fxq 'Environment=OLLAMA_MODELS=%S/hindsight-embeddings/models' "$embeddings"
                grep -Fxq 'Requires=hindsight-embeddings.service' "$daemon"
                grep -Fxq 'After=hindsight-embeddings.service' "$daemon"
                models="$(sed -n 's/^Environment=HINDSIGHT_EMBEDDING_MODEL_SOURCE=//p' "$embeddings")"
                test -n "$models"
                manifest="$models/manifests/registry.ollama.ai/library/qwen3-embedding/0.6b"
                test -f "$manifest"
                test ! -L "$manifest"
                echo 'ac6da0dfba84a81fdbfbaf330198c33cd77c4cdfc53e8bc50eb581914a15621d' " $manifest" | sha256sum -c
                for digest in $(jq -r '.config.digest, .layers[].digest' "$manifest"); do
                  test -s "$models/blobs/''${digest/:/-}"
                done

                test -f "$units/hindsight-postgres.service"
                test -f "$units/hindsight-codex-install.service"
                test -f "$units/hindsight-codex-install.timer"
                test -f "$homeFiles/.config/systemd/user/hindsight-daemon-start.timer"
                test -f "$homeFiles/.config/systemd/user/hindsight-codex-history-import.service"
                test -f "$homeFiles/.config/systemd/user/hindsight-codex-history-import.timer"
                test -f "$homeFiles/.config/systemd/user/hindsight-claude-install.service"
                test -f "$homeFiles/.config/systemd/user/hindsight-claude-install.timer"
                test -f "$homeFiles/.config/systemd/user/hindsight-claude-history-import.service"
                test -f "$homeFiles/.config/systemd/user/hindsight-claude-history-import.timer"
                # A user-manager reload must not restart inactive installers.
                for harness in codex claude; do
                  unit="$homeFiles/.config/systemd/user/hindsight-$harness-install.service"
                  ! grep -Fq 'WantedBy=default.target' "$unit"
                  grep -Fq 'OnStartupSec=1min' \
                    "$homeFiles/.config/systemd/user/hindsight-$harness-install.timer"
                  installer="$(sed -n 's/^ExecStart=//p' "$unit")"
                  ! grep -Fq 'npx --yes' "$installer"
                  shared="$(sed -n 's/.*\(\/nix\/store\/[^ ]*-install-hindsight\/bin\/install-hindsight\) install.*/\1/p' "$installer")"
                  test -x "$shared"
                  grep -Fq 'exec flock' "$shared"
                  runtime="$(sed -n 's/.*node \([^ ]*\)\/installer.js.*/\1/p' "$shared")"
                  test -f "$runtime/codex-stop-hook.js"
                  grep -Fq 'function stageRuntime(c) { return c;' "$runtime/installer.js"
                  grep -Fq 'const hits = await client.searchKnowledgePages(args.query);' "$runtime/mcp-server.js"
                done
                test ! -e "$homeFiles/.codex/config.toml"
                test ! -e "$homeFiles/.codex/hooks.json"
                test ! -e "$homeFiles/.config/systemd/user/serena-runtime-install.service"
              done
              touch "$out"
            '';
        voxtype-integration = pkgs.runCommand "check-voxtype-integration" { } ''
          for profile in jwilger-t14; do
            homeFiles="${self.homeConfigurations."jwilger@jwilger-t14".activationPackage}/home-files"
            config="$homeFiles/.config/voxtype/config.toml"
            service="$homeFiles/.config/systemd/user/voxtype.service"
            hyprland="$homeFiles/.config/hypr/hyprland.lua"
            test -f "$config"
            test -f "$service"
            ${pkgs.voxtype}/bin/voxtype --config "$config" config >/dev/null
            grep -Fq 'enabled = false' "$config"
            grep -Fq 'on_recording_start = true' "$config"
            grep -Fq 'on_recording_stop = true' "$config"
            grep -Fxq 'enabled = false' <(grep -A 1 '^\[osd\]$' "$config" | tail -n 1)
            grep -Fq 'PartOf=graphical-session.target' "$service"
            grep -Fq 'WantedBy=graphical-session.target' "$service"
            grep -Fq 'SCROLL_LOCK' "$hyprland"
            grep -Fq 'voxtype record toggle' "$hyprland"
            grep -Fq 'systemctl --user start voxtype.service' "$hyprland"
            test ! -e "$homeFiles/.local/bin/voice-dictation"
          done
          touch "$out"
        '';
        hyprland-desktop-controls =
          let
            generatedConfig =
              profile:
              pkgs.writeText "${profile}-hyprland.lua"
                self.homeConfigurations."jwilger@${profile}".config.xdg.configFile."hypr/hyprland.lua".text;
            plugin =
              self.homeConfigurations."jwilger@jwilger-t14".config.xdg.dataFile."noctalia/plugins/hypr-layout-switcher".source;
          in
          pkgs.runCommand "check-hyprland-desktop-controls"
            {
              nativeBuildInputs = [
                pkgs.lua5_5
                pkgs.python3
              ];
            }
            ''
              lua ${./tests/hyprland-desktop-controls.lua} ${./modules/home/desktop/hyprland/desktop-controls.lua}
              lua ${./tests/hyprland-generated-config.lua} ${generatedConfig "jwilger-t14"} jwilger-t14
              python ${./tests/noctalia-desktop-controls.py} ${./modules/home/desktop/noctalia} ${plugin}
              python ${./tests/verify-hyprland-config.py} ${pkgs.hyprland}/bin/Hyprland \
                ${./modules/home/desktop/hyprland} ${generatedConfig "jwilger-t14"}
              touch "$out"
            '';
        noctalia-startup-order = pkgs.runCommand "check-noctalia-startup" { } ''
          homeFiles=${self.homeConfigurations."jwilger@jwilger-t14".activationPackage}/home-files
          hyprlandConfig="$homeFiles/.config/hypr/hyprland.lua"
          noctaliaConfig=${./modules/home/desktop/noctalia/config.toml}

          grep -Fq 'hl.on("hyprland.start"' "$hyprlandConfig"
          grep -Fq 'noctalia --daemon' "$hyprlandConfig"
          grep -Fq '["disable_hyprland_logo"] = true' "$hyprlandConfig"
          grep -Fq 'transition_on_startup = false' "$noctaliaConfig"
          test ! -e "$homeFiles/.config/systemd/user/noctalia-hyprland.service"
          test ! -e "$homeFiles/.config/systemd/user/noctalia-wallpaper.service"

          touch "$out"
        '';
        onepassword-startup =
          let
            semanticTest = pkgs.writeShellScript "onepassword-keyring-semantic-test" ''
              set -euo pipefail

              helper="$1"
              test_root="$TMPDIR/keyring-semantic"
              export HOME="$test_root/home"
              export XDG_CONFIG_HOME="$HOME/.config"
              export XDG_DATA_HOME="$HOME/.local/share"
              export XDG_RUNTIME_DIR="$test_root/runtime"
              mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME" "$XDG_RUNTIME_DIR"
              chmod 700 "$HOME" "$XDG_RUNTIME_DIR"

              daemon_pid=
              stop_daemon() {
                if [[ -n "$daemon_pid" ]]; then
                  kill "$daemon_pid" 2>/dev/null || true
                  wait "$daemon_pid" 2>/dev/null || true
                  daemon_pid=
                fi
              }
              trap stop_daemon EXIT

              start_daemon() {
                if [[ "$1" == --initialize ]]; then
                  printf '%s' fixture-pass \
                    | ${pkgs.gnome-keyring}/bin/gnome-keyring-daemon \
                      --foreground --components=secrets --unlock \
                      >"$test_root/daemon.log" 2>&1 &
                else
                  ${pkgs.gnome-keyring}/bin/gnome-keyring-daemon \
                    --foreground --components=secrets \
                    >"$test_root/daemon.log" 2>&1 &
                fi
                daemon_pid=$!
                for _ in $(seq 1 100); do
                  if ${pkgs.glib}/bin/gdbus call --session \
                    --dest org.freedesktop.DBus \
                    --object-path /org/freedesktop/DBus \
                    --method org.freedesktop.DBus.NameHasOwner \
                    org.freedesktop.secrets 2>/dev/null | grep -Fq true; then
                    return 0
                  fi
                  sleep 0.05
                done
                return 1
              }

              start_daemon --initialize
              "$helper" --check-only
              stop_daemon
              start_daemon --locked

              set +e
              "$helper" --check-only
              check_status=$?
              set -e
              test "$check_status" -eq 3

              # Wait until the helper has linearized the initial Locked=true
              # reply and is blocked reading stdin, then replace the service
              # owner. The password must not be sent to the replacement owner.
              coproc TAKEOVER_HELPER {
                exec "$helper" >"$test_root/takeover.stdout" 2>"$test_root/takeover.stderr"
              }
              takeover_pid=$TAKEOVER_HELPER_PID
              takeover_input_fd="''${TAKEOVER_HELPER[1]}"
              waiting_for_password=false
              for _ in $(seq 1 100); do
                if grep -Fq pipe_read "/proc/$takeover_pid/wchan" 2>/dev/null; then
                  waiting_for_password=true
                  break
                fi
                sleep 0.05
              done
              test "$waiting_for_password" = true
              stop_daemon
              start_daemon --locked
              printf '%s' fixture-pass >&"$takeover_input_fd"
              exec {takeover_input_fd}>&-
              set +e
              wait "$takeover_pid"
              takeover_status=$?
              set -e
              test "$takeover_status" -ne 0
              set +e
              "$helper" --check-only
              check_status=$?
              set -e
              test "$check_status" -eq 3

              if printf '%s' wrong-password \
                | "$helper" >"$test_root/wrong.stdout" 2>"$test_root/wrong.stderr"; then
                exit 1
              fi
              set +e
              "$helper" --check-only
              check_status=$?
              set -e
              test "$check_status" -eq 3

              if printf '%s' "" \
                | "$helper" >"$test_root/empty.stdout" 2>"$test_root/empty.stderr"; then
                exit 1
              fi
              set +e
              "$helper" --check-only
              check_status=$?
              set -e
              test "$check_status" -eq 3

              if head -c 4097 /dev/zero \
                | tr '\\0' x \
                | "$helper" >"$test_root/oversized.stdout" 2>"$test_root/oversized.stderr"; then
                exit 1
              fi
              set +e
              "$helper" --check-only
              check_status=$?
              set -e
              test "$check_status" -eq 3

              printf '%s' fixture-pass \
                | "$helper" >"$test_root/success.stdout" 2>"$test_root/success.stderr"
              "$helper" --check-only

              test ! -s "$test_root/success.stdout"
              test ! -s "$test_root/takeover.stdout"
              test ! -s "$test_root/wrong.stdout"
              test ! -s "$test_root/empty.stdout"
              test ! -s "$test_root/oversized.stdout"
              test ! -s "$test_root/success.stderr"
              for error_output in \
                "$test_root/takeover.stderr" \
                "$test_root/wrong.stderr" \
                "$test_root/empty.stderr" \
                "$test_root/oversized.stderr"; do
                grep -Fxq 'Could not unlock the login keyring.' "$error_output"
                test "$(wc -l < "$error_output")" -eq 1
              done
              for output in \
                "$test_root/daemon.log" \
                "$test_root/takeover.stdout" "$test_root/takeover.stderr" \
                "$test_root/wrong.stdout" "$test_root/wrong.stderr" \
                "$test_root/empty.stdout" "$test_root/empty.stderr" \
                "$test_root/oversized.stdout" "$test_root/oversized.stderr" \
                "$test_root/success.stdout" "$test_root/success.stderr"; do
                if grep -Fq fixture-pass "$output"; then
                  exit 1
                fi
              done
            '';
            recoveryOp = pkgs.writeShellScript "onepassword-recovery-test-op" ''
              set -euo pipefail

              count_file="$RECOVERY_TEST_ROOT/op-count"
              count=0
              if [[ -e "$count_file" ]]; then
                count="$(<"$count_file")"
              fi
              count=$((count + 1))
              printf '%s\n' "$count" >"$count_file"

              if [[ "$RECOVERY_TEST_SCENARIO" == third-success && "$count" -eq 3 ]] \
                || [[ "$RECOVERY_TEST_SCENARIO" == readiness-recovery && "$count" -eq 1 ]]; then
                printf '%s' recovery-fixture-secret
                exit 0
              fi
              exit 1
            '';
            recoveryHelper = pkgs.writeShellScript "onepassword-recovery-test-helper" ''
              set -euo pipefail

              if [[ "''${1-}" == --check-only ]]; then
                check_count_file="$RECOVERY_TEST_ROOT/check-count"
                check_count=0
                if [[ -e "$check_count_file" ]]; then
                  check_count="$(<"$check_count_file")"
                fi
                check_count=$((check_count + 1))
                printf '%s\n' "$check_count" >"$check_count_file"
                if [[ -e "$RECOVERY_TEST_ROOT/unlocked" ]]; then
                  exit 0
                fi
                if [[ "$RECOVERY_TEST_SCENARIO" == deadline-rollover ]]; then
                  exit 1
                fi
                if [[ "$RECOVERY_TEST_SCENARIO" == readiness-recovery && "$check_count" -lt 3 ]]; then
                  exit 1
                fi
                exit 3
              fi

              secret=
              IFS= read -r secret || true
              if [[ "$secret" != recovery-fixture-secret ]]; then
                exit 1
              fi
              touch "$RECOVERY_TEST_ROOT/unlocked"
            '';
            recoverySleep = pkgs.writeShellScript "onepassword-recovery-test-sleep" ''
              set -euo pipefail
              printf '%s\n' "$1" >>"$RECOVERY_TEST_ROOT/sleeps"
            '';
            recoveryNotify = pkgs.writeShellScript "onepassword-recovery-test-notify" ''
              set -euo pipefail
              printf 'notified\n' >>"$RECOVERY_TEST_ROOT/notifications"
            '';
            recoveryTest = pkgs.writeShellScript "onepassword-keyring-recovery-test" ''
              set -euo pipefail

              production_script="$1"
              test_root="$TMPDIR/keyring-recovery"
              test_script="$test_root/unlock-test"
              mkdir -p "$test_root"

              ${pkgs.gnused}/bin/sed \
                -e 's|^op_bin=.*$|op_bin=${recoveryOp}|' \
                -e '/^if \[\[ -x \/run\/wrappers\/bin\/op \]\]; then$/,/^fi$/d' \
                -e 's|^keyring_helper=.*$|keyring_helper=${recoveryHelper}|' \
                -e 's|^sleep_bin=.*$|sleep_bin=${recoverySleep}|' \
                -e 's|^notify_bin=.*$|notify_bin=${recoveryNotify}|' \
                "$production_script" >"$test_script"
              chmod 700 "$test_script"

              run_case() {
                case_name="$1"
                expected_status="$2"
                case_root="$test_root/$case_name"
                mkdir -p "$case_root"
                export RECOVERY_TEST_ROOT="$case_root"
                export RECOVERY_TEST_SCENARIO="$case_name"

                set +e
                "$test_script" >"$case_root/stdout" 2>"$case_root/stderr"
                status=$?
                set -e
                test "$status" -eq "$expected_status"
              }

              mkdir -p "$test_root/already-unlocked"
              touch "$test_root/already-unlocked/unlocked"
              run_case already-unlocked 0
              test ! -e "$test_root/already-unlocked/op-count"
              test ! -e "$test_root/already-unlocked/sleeps"
              test ! -e "$test_root/already-unlocked/notifications"

              run_case readiness-recovery 0
              test "$(<"$test_root/readiness-recovery/op-count")" -eq 1
              printf '30\n2\n' >"$test_root/expected-readiness-sleeps"
              cmp \
                "$test_root/expected-readiness-sleeps" \
                "$test_root/readiness-recovery/sleeps"
              test ! -e "$test_root/readiness-recovery/notifications"

              deadline_script="$test_root/unlock-deadline-test"
              ${pkgs.gnused}/bin/sed \
                '/readiness_remaining=.*readiness_deadline - SECONDS/c\          readiness_remaining=0' \
                "$test_script" >"$deadline_script"
              chmod 700 "$deadline_script"
              export RECOVERY_TEST_ROOT="$test_root/deadline-rollover"
              export RECOVERY_TEST_SCENARIO=deadline-rollover
              mkdir -p "$RECOVERY_TEST_ROOT"
              set +e
              "$deadline_script" \
                >"$RECOVERY_TEST_ROOT/stdout" 2>"$RECOVERY_TEST_ROOT/stderr"
              deadline_status=$?
              set -e
              test "$deadline_status" -eq 1
              test "$(<"$RECOVERY_TEST_ROOT/check-count")" -eq 1
              test ! -e "$RECOVERY_TEST_ROOT/op-count"
              grep -Fxq 30 "$RECOVERY_TEST_ROOT/sleeps"
              test "$(wc -l <"$RECOVERY_TEST_ROOT/notifications")" -eq 1

              run_case third-success 0
              test "$(<"$test_root/third-success/op-count")" -eq 3
              printf '30\n120\n480\n' >"$test_root/expected-sleeps"
              cmp "$test_root/expected-sleeps" "$test_root/third-success/sleeps"
              test ! -e "$test_root/third-success/notifications"
              grep -Fq \
                'gnome-keyring-unlock: phase=complete attempt=3 result=unlocked' \
                "$test_root/third-success/stderr"

              run_case exhausted 1
              test "$(<"$test_root/exhausted/op-count")" -eq 3
              cmp "$test_root/expected-sleeps" "$test_root/exhausted/sleeps"
              test "$(wc -l <"$test_root/exhausted/notifications")" -eq 1
              grep -Fq \
                'gnome-keyring-unlock: phase=complete attempt=3 result=exhausted' \
                "$test_root/exhausted/stderr"

              if grep -R -Fq recovery-fixture-secret \
                "$test_root/already-unlocked/stdout" \
                "$test_root/already-unlocked/stderr" \
                "$test_root/readiness-recovery/stdout" \
                "$test_root/readiness-recovery/stderr" \
                "$test_root/deadline-rollover/stdout" \
                "$test_root/deadline-rollover/stderr" \
                "$test_root/third-success/stdout" \
                "$test_root/third-success/stderr" \
                "$test_root/exhausted/stdout" \
                "$test_root/exhausted/stderr" \
                "$test_root/third-success/sleeps" \
                "$test_root/exhausted/sleeps" \
                "$test_root/exhausted/notifications"; then
                exit 1
              fi
              ! grep -Fq 'systemctl' "$test_script"
              ! grep -Fq 'restart' "$test_script"
            '';
            testDbusDaemon = pkgs.writeShellScript "onepassword-test-dbus-daemon" ''
              args=()
              for arg in "$@"; do
                if [[ "$arg" != --session ]]; then
                  args+=("$arg")
                fi
              done
              exec ${pkgs.dbus}/bin/dbus-daemon \
                --config-file=${pkgs.dbus}/share/dbus-1/session.conf \
                "''${args[@]}"
            '';
          in
          pkgs.runCommand "check-onepassword-startup"
            {
              nativeBuildInputs = [
                pkgs.coreutils
                pkgs.dbus
                pkgs.gnugrep
              ];
            }
            ''
                  homeFiles=${self.homeConfigurations."jwilger@jwilger-t14".activationPackage}/home-files
                  hyprlandConfig="$homeFiles/.config/hypr/hyprland.lua"
                  onepasswordService="$homeFiles/.config/systemd/user/tenkr-onepassword.service"
                  onepasswordCliService="$homeFiles/.config/systemd/user/tenkr-onepassword-cli.service"
                  keyringService="$homeFiles/.config/systemd/user/tenkr-gnome-keyring-unlock.service"
                  keyringLaunchService="$homeFiles/.config/systemd/user/tenkr-gnome-keyring-unlock-launch.service"
                  keyringRetryService="$homeFiles/.config/systemd/user/tenkr-gnome-keyring-unlock-retry.service"
                  unlockScript="$(sed -n 's/^ExecStart=//p' "$keyringService")"
                  unlockHelper="$({ grep -oE '/nix/store/[a-z0-9]+-unlock-gnome-keyring-from-stdin-1/bin/unlock-gnome-keyring-from-stdin' "$unlockScript" || true; } | head -n 1)"
                  unlockSource="$(sed -n 's/^# Audited helper source: //p' "$unlockScript")"

                  test ! -e "$hyprlandConfig" || ! grep -Fq '1password --silent' "$hyprlandConfig"
                  test ! -e "$hyprlandConfig" || ! grep -Fq 'op read --no-newline' "$hyprlandConfig"
                  grep -Fq 'After=wayland-session-waitenv.service' "$onepasswordService"
                  ! grep -Eq '^After=([^[:space:]]+[[:space:]]+)*graphical-session\.target([[:space:]]|$)' "$onepasswordService"
                  grep -Fq '1password --silent' "$onepasswordService"
                  grep -Fq 'Wants=tenkr-onepassword.service' "$onepasswordCliService"
                  grep -Fq 'OP_SOCK=%t/onepassword/op-daemon.sock' "$onepasswordCliService"
                  grep -Fq 'onepassword-cli-daemon' "$onepasswordCliService"
                  grep -Fq 'Wants=tenkr-onepassword-cli.service' "$keyringService"
                  grep -Fq 'Wants=tenkr-onepassword.service' "$keyringService"
                  grep -Fq 'After=tenkr-onepassword-cli.service' "$keyringService"
                  grep -Fq 'After=tenkr-onepassword.service' "$keyringService"
                  grep -Fq 'PartOf=graphical-session.target' "$keyringService"
                  ! grep -Fq 'WantedBy=graphical-session.target' "$keyringService"
                  ! grep -Fq 'StartLimit' "$keyringService"
                  ! grep -Fq 'Restart=' "$keyringService"
                  grep -Fq 'LimitCORE=0' "$keyringService"
                  grep -Fq 'Wants=tenkr-onepassword.service' "$keyringLaunchService"
                  grep -Fq 'Wants=tenkr-onepassword-cli.service' "$keyringLaunchService"
                  grep -Fq 'After=tenkr-onepassword.service' "$keyringLaunchService"
                  grep -Fq 'After=tenkr-onepassword-cli.service' "$keyringLaunchService"
                  grep -Fq 'PartOf=graphical-session.target' "$keyringLaunchService"
                  grep -Fq 'WantedBy=graphical-session.target' "$keyringLaunchService"
                  grep -Fq 'Type=oneshot' "$keyringLaunchService"
                  grep -Fq 'RemainAfterExit=true' "$keyringLaunchService"
                  grep -Fq 'systemctl --user start --no-block tenkr-gnome-keyring-unlock.service' "$keyringLaunchService"
                  ! grep -Fq 'TimeoutStartSec=' "$keyringLaunchService"
                  grep -Fq 'systemctl --user start --no-block tenkr-gnome-keyring-unlock.service' "$keyringRetryService"
                  ! grep -Fq 'restart' "$keyringRetryService"
                  test -x "$unlockScript"
                  test -x "$unlockHelper"
                  test -f "$unlockSource"
                  grep -Fq 'read --no-newline' "$unlockScript"
                  grep -Fq -- "--account 'MRECLJED3JFMFCCB6ZS3D5AIZU'" "$unlockScript"
                  grep -Fq 'op://Personal/gqwzhhx32czatrq4wckuqzzo5q/password' "$unlockScript"
                  ! grep -Fq 'gnome-keyring-daemon' "$unlockScript"
                  grep -Fq 'ReadAlias' "$unlockSource"
                  grep -Fq 'UnlockWithMasterPassword' "$unlockSource"
                  grep -Fq 'Locked' "$unlockSource"
                  grep -Fq 'owner_is_current' "$unlockSource"
                  grep -Fq '#define MAX_PASSWORD_BYTES 4096' "$unlockSource"
                  grep -Fq 'STDIN_FILENO' "$unlockSource"
                  grep -Fq 'g_strcmp0 (session_algorithm, "plain") == 0' "$unlockSource"
                  ! grep -Eq '\b(getenv|fopen|open) *\(' "$unlockSource"
                  owner_check_count="$(grep -c 'owner_is_current (connection, owner' "$unlockSource")"
                  test "$owner_check_count" -eq 6

                  alias_line="$(grep -n 'collection = read_login_alias' "$unlockSource" | cut -d: -f1)"
                  alias_decision_line="$(grep -n 'strcmp (collection, "/")' "$unlockSource" | cut -d: -f1)"
                  alias_owner_line="$(awk -v start="$alias_line" -v end="$alias_decision_line" \
                    'NR > start && NR < end && /owner_is_current \(connection, owner/ { print NR; exit }' \
                    "$unlockSource")"
                  test -n "$alias_owner_line"

                  initial_locked_line="$(grep -n 'if (!read_locked' "$unlockSource" | head -n 1 | cut -d: -f1)"
                  initial_decision_line="$(grep -n 'if (!locked)' "$unlockSource" | head -n 1 | cut -d: -f1)"
                  initial_owner_line="$(awk -v start="$initial_locked_line" -v end="$initial_decision_line" \
                    'NR > start && NR < end && /owner_is_current \(connection, owner/ { print NR; exit }' \
                    "$unlockSource")"
                  test -n "$initial_owner_line"

                  unlock_line="$(grep -n '"UnlockWithMasterPassword"' "$unlockSource" | cut -d: -f1)"
                  final_locked_line="$(grep -n 'if (!read_locked' "$unlockSource" | tail -n 1 | cut -d: -f1)"
                  final_decision_line="$({ grep -n 'if (locked)' "$unlockSource" || true; } | tail -n 1 | cut -d: -f1)"
                  final_owner_line="$(awk -v start="$final_locked_line" -v end="$final_decision_line" \
                    'NR > start && NR < end && /owner_is_current \(connection, owner/ { print NR; exit }' \
                    "$unlockSource")"
                  test "$final_locked_line" -gt "$unlock_line"
                  test -n "$final_decision_line"
                  test -n "$final_owner_line"

                  dbus_call_timeout="$(sed -n 's/^# dbus_call_timeout=//p' "$unlockScript")"
                  readiness_timeout="$(sed -n 's/^readiness_timeout=//p' "$unlockScript")"
                  initial_settle="$(sed -n 's/^initial_settle=//p' "$unlockScript")"
                  approval_timeout="$(sed -n 's/^approval_timeout=//p' "$unlockScript")"
                  max_attempts="$(sed -n 's/^max_attempts=//p' "$unlockScript")"
                  post_read_dbus_calls="$(sed -n 's/^# post_read_dbus_calls=//p' "$unlockScript")"
                  kill_after="$(sed -n 's/^kill_after=//p' "$unlockScript")"
                  timeout_headroom="$(sed -n 's/^# timeout_headroom=//p' "$unlockScript")"
                  service_timeout="$(sed -n 's/^TimeoutStartSec=//p' "$keyringService")"
                  for timeout_value in \
                    "$dbus_call_timeout" "$readiness_timeout" "$approval_timeout" \
                    "$initial_settle" "$max_attempts" "$post_read_dbus_calls" \
                    "$kill_after" "$timeout_headroom" "$service_timeout"; do
                    test -n "$timeout_value"
                  done
                  expected_service_timeout=$((
                    initial_settle + 120 + 480
                    + max_attempts * (
                      readiness_timeout + approval_timeout
                      + post_read_dbus_calls * dbus_call_timeout + kill_after
                    )
                    + timeout_headroom
                  ))
                  test "$approval_timeout" -ge 120
                  test "$max_attempts" -eq 3
                  grep -Fq 'backoffs=(120 480)' "$unlockScript"
                  test "$service_timeout" -eq "$expected_service_timeout"

              ${pkgs.dbus}/bin/dbus-run-session \
                --dbus-daemon=${testDbusDaemon} \
                -- ${semanticTest} "$unlockHelper"

                  ${recoveryTest} "$unlockScript"

                  touch "$out"
            '';
        hyprland-catppuccin-borders = pkgs.runCommand "check-hyprland-catppuccin-borders" { } ''
          hyprlandConfig=${
            self.homeConfigurations."jwilger@jwilger-t14".activationPackage
          }/home-files/.config/hypr/hyprland.lua

          grep -Fq '["active_border"] = "rgb(cba6f7)"' "$hyprlandConfig"
          grep -Fq '["inactive_border"] = "rgb(1e1e2e)"' "$hyprlandConfig"
          grep -Fq '["border_active"] = "rgb(fab387)"' "$hyprlandConfig"
          grep -Fq '["border_inactive"] = "rgb(1e1e2e)"' "$hyprlandConfig"
          grep -Fq '["border_locked_active"] = "rgb(f38ba8)"' "$hyprlandConfig"
          grep -Fq '["border_locked_inactive"] = "rgb(1e1e2e)"' "$hyprlandConfig"

          touch "$out"
        '';
        interface =
          assert self.homeModules.default == self.homeModules.jwilger;
          pkgs.emptyDirectory;
      };

      formatter.${system} = pkgs.nixfmt;
    };
}
