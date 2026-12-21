{
  config,
  lib,
  pkgs,
  ...
}:
let
  retentionDays = 7;
  codex = lib.getExe config.programs.codex.package;
  codexSessionPrune = pkgs.writeShellApplication {
    name = "codex-session-prune";
    # The CLI collapses thread/delete errors to "failed to delete session".
    # Use the same Codex operation over stdio to distinguish retained forks.
    text = ''
      exec ${lib.getExe pkgs.python3} ${../../scripts/codex-session-prune.py} \
        ${codex} ${toString retentionDays}
    '';
  };
in
{
  systemd.user.services = {
    codex-session-prune = {
      Unit = {
        Description = "Prune stale local Codex sessions";
        ConditionFileIsExecutable = codex;
      };
      Service = {
        ExecStart = "${codexSessionPrune}/bin/codex-session-prune";
        Type = "oneshot";
      };
    };
  };

  systemd.user.timers.codex-session-prune = {
    Unit.Description = "Daily local Codex session retention";
    Timer = {
      OnCalendar = "daily";
      Persistent = true;
      RandomizedDelaySec = "30m";
    };
    Install.WantedBy = [ "timers.target" ];
  };
}
