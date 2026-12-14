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
  python = pkgs.python3.withPackages (ps: [ ps.tomlkit ]);
  migrate = pkgs.writeText "ironclaw-splash.py" ''
    import os
    from pathlib import Path
    import tempfile
    import tomlkit

    path = Path.home() / ".ironclaw/reborn/config.toml"
    doc = tomlkit.parse(path.read_text()) if path.exists() else tomlkit.document()
    if "webui" not in doc:
        doc["webui"] = {"listen_host": "${webHost}", "listen_port": ${toString webPort}}
    llm = doc.setdefault("llm", tomlkit.table())
    llm["default"] = {
        "provider_id": "openai_compatible",
        "model": "qwen4-unbound",
        "base_url": "https://jwilger-mbp-m4.pintail-armadillo.ts.net/v1",
        "api_key_env": "SPLASH_API_KEY",
    }
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as out:
        out.write(tomlkit.dumps(doc))
    os.replace(out.name, path)
  '';
  serve = pkgs.writeShellApplication {
    name = "serve-ironclaw";
    text = ''
      SPLASH_API_KEY=$(< /run/secrets/splash-token)
      test -n "$SPLASH_API_KEY"
      export SPLASH_API_KEY
      exec ${lib.getExe ironclaw} serve --host ${webHost} --port ${toString webPort}
    '';
  };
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
  slackProxyConfig = pkgs.writeText "ironclaw-slack.Caddyfile" ''
    {
      admin off
      persist_config off
    }

    http:// {
      bind unix/{$RUNTIME_DIRECTORY}/events.sock
      @events {
        method POST
        expression `{http.request.orig_uri} == "/webhooks/extensions/slack/events"`
      }
      handle @events {
        reverse_proxy ${webHost}:${toString webPort} {
          header_up -Tailscale-*
          header_up -Authorization
          header_up -Cookie
        }
      }
      handle {
        respond 404
      }
    }
  '';
  prepare = pkgs.writeShellApplication {
    name = "prepare-ironclaw";
    runtimeInputs = [ pkgs.coreutils ];
    text = ''
      install -d -m 0700 "$HOME/.ironclaw/reborn"
      ${python}/bin/python ${migrate}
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

    # Keep public ingress on a separate listener from the account-restricted UI.
    systemd.user.services.ironclaw-slack = {
      Unit = {
        Description = "Slack events proxy for IronClaw";
        After = [ "ironclaw-reborn.service" ];
        Wants = [ "ironclaw-reborn.service" ];
      };
      Service = {
        Type = "notify";
        ExecStart = "${lib.getExe pkgs.caddy} run --config ${slackProxyConfig} --adapter caddyfile";
        RuntimeDirectory = "ironclaw-slack";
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
        ExecStart = lib.getExe serve;
        Environment = [
          "IRONCLAW_DISABLE_OS_KEYCHAIN=1"
          "IRONCLAW_REBORN_HOME=%h/.ironclaw/reborn"
          # Standalone includes workspace and shell tools with approval gates.
          "IRONCLAW_REBORN_PROFILE=local-dev"
          # Extension OAuth callbacks must return through the private HTTPS proxy.
          "IRONCLAW_REBORN_WEBUI_BASE_URL=https://jwilger-t14.pintail-armadillo.ts.net:8443"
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
