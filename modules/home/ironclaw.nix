{
  config,
  lib,
  pkgs,
  ...
}:
let
  ironclaw = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "ironclaw";
    version = "1.4.1";
    src = pkgs.fetchurl {
      url = "https://github.com/nearai/ironclaw/releases/download/ironclaw-v${version}/ironclaw-x86_64-unknown-linux-gnu.tar.gz";
      hash = "sha256-criT0+j19aQxz6+bxI6drnF1Xi0EmrQRnAZG01LaRjA=";
    };
    nativeBuildInputs = [ pkgs.autoPatchelfHook ];
    buildInputs = [ pkgs.stdenv.cc.cc.lib ];
    dontBuild = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 ironclaw "$out/bin/ironclaw"
      runHook postInstall
    '';
    meta.mainProgram = "ironclaw";
  };
  # The Mac's Ollama accepts its Tailscale IP as the HTTP host.
  ollamaBaseUrl = "http://100.98.58.77:11434";
  webHost = "127.0.0.1";
  webPort = 3117;
  tailscaleProxyConfig = pkgs.writeText "ironclaw-tailscale.Caddyfile" ''
    {
      admin off
    }

    http:// {
      # Serve authenticates the caller and replaces the Tailscale identity headers.
      bind unix/{$RUNTIME_DIRECTORY}/serve.sock
      @owner header Tailscale-User-Login john.wilger@10kr.co
      handle @owner {
        reverse_proxy ${webHost}:${toString webPort} {
          header_up -Tailscale-User-*
        }
      }
      handle {
        respond 403
      }
    }
  '';
  initialConfig = (pkgs.formats.toml { }).generate "ironclaw-config.toml" {
    webui = {
      listen_host = webHost;
      listen_port = webPort;
    };
    llm.default = {
      provider_id = "ollama";
      base_url = ollamaBaseUrl;
      model = "qwen3.5:9b";
    };
  };
  prepare = pkgs.writeShellApplication {
    name = "prepare-ironclaw";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      install -d -m 0700 "$HOME/.ironclaw/reborn"
      if [[ ! -e "$HOME/.ironclaw/reborn/config.toml" ]]; then
        install -m 0600 ${initialConfig} "$HOME/.ironclaw/reborn/config.toml"
      fi
      if [[ ! -e "$HOME/.ironclaw/reborn/webui-token" ]]; then
        ${lib.getExe ironclaw} config set webui.token --rotate >/dev/null
      fi
    '';
  };
in
{
  config = lib.mkIf (config.jwilger.hostProfile == "jwilger-t14") {
    home.packages = [ ironclaw ];

    systemd.user.services.ironclaw-tailscale = {
      Unit = {
        Description = "Account-restricted Tailscale proxy for IronClaw";
        After = [ "ironclaw-reborn.service" ];
        Wants = [ "ironclaw-reborn.service" ];
      };
      Service = {
        Type = "exec";
        ExecStart = "${lib.getExe pkgs.caddy} run --config ${tailscaleProxyConfig} --adapter caddyfile";
        RuntimeDirectory = "ironclaw-tailscale";
        RuntimeDirectoryMode = "0700";
        Restart = "on-failure";
      };
      Install.WantedBy = [ "default.target" ];
    };

    systemd.user.services.ironclaw-reborn = {
      Unit.Description = "Personal IronClaw agent";
      Service = {
        Type = "exec";
        ExecStartPre = lib.getExe prepare;
        ExecStart = "${lib.getExe ironclaw} serve --host ${webHost} --port ${toString webPort}";
        Environment = [
          "IRONCLAW_DISABLE_OS_KEYCHAIN=1"
          "IRONCLAW_REBORN_HOME=%h/.ironclaw/reborn"
          "IRONCLAW_REBORN_PROFILE=local-dev"
          "IRONCLAW_REBORN_WORKSPACE_ROOT=%S/ironclaw-workspace"
          # Cold local runs must process the agent's full tool prompt before streaming.
          "LLM_REQUEST_TIMEOUT_SECS=600"
        ];
        StateDirectory = "ironclaw-workspace";
        StateDirectoryMode = "0700";
        UMask = "0077";
        Restart = "on-failure";
        RestartSec = "10s";
        TimeoutStartSec = "30min";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}
