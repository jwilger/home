{ config, pkgs, ... }:
let
  t3code = pkgs.t3code.override {
    # Keep T3 Code on the same Codex CLI that Home Manager installs.
    codex = config.programs.codex.package;
  };
in
{
  home.packages = [ t3code ];

  systemd.user.services.t3code = {
    Unit.Description = "T3 Code background server";
    Service = {
      WorkingDirectory = "%h";
      Environment = "PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin";
      # Keep the backend on loopback. Port 443 on Tailscale already serves another app.
      ExecStart = "${t3code}/bin/t3 serve --host 127.0.0.1 --port 3773 --tailscale-serve --tailscale-serve-port 8443";
      Restart = "on-failure";
      RestartSec = "5s";
      # `t3 serve` prints a startup pairing credential to stdout.
      StandardOutput = "null";
    };
    Install.WantedBy = [ "default.target" ];
  };
}
