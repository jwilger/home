{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.jwilger.autoApply;
  autoApply = pkgs.writeShellApplication {
    name = "home-auto-apply";
    runtimeInputs = [
      pkgs.coreutils
      pkgs.git
      pkgs.nix
    ];
    text = ''
      export HOME_AUTO_APPLY_CHECKOUT=${lib.escapeShellArg cfg.checkout}
      export HOME_AUTO_APPLY_REMOTE=${lib.escapeShellArg cfg.remote}
      export HOME_AUTO_APPLY_CONFIGURATION=${lib.escapeShellArg "jwilger@${config.jwilger.hostProfile}"}
      exec ${pkgs.bash}/bin/bash ${../../scripts/home-auto-apply}
    '';
  };
in
{
  options.jwilger.autoApply = {
    checkout = lib.mkOption {
      type = lib.types.str;
      default = "${config.home.homeDirectory}/src/home";
      description = "Local checkout of this repository that is kept current.";
    };
    remote = lib.mkOption {
      type = lib.types.str;
      default = "https://github.com/jwilger/home.git";
      description = "Public URL the default branch is fetched from.";
    };
  };

  config = {
    home.packages = [ autoApply ];
    systemd.user.services.home-auto-apply = {
      Unit = {
        Description = "Apply the Home Manager configuration from the repository";
        # Activation runs inside this service; restarting it would kill the
        # activation that is replacing it.
        X-SwitchMethod = "keep-old";
      };
      Service = {
        Type = "oneshot";
        ExecStart = lib.getExe autoApply;
      };
    };
    systemd.user.timers.home-auto-apply = {
      Unit.Description = "Check the repository for Home Manager updates";
      Timer = {
        # The user manager starts at login.
        OnStartupSec = "3min";
        # The four nightly CI updaters are scheduled by 09:38 UTC.
        OnCalendar = "*-*-* 12:00:00 UTC";
        Persistent = true;
        RandomizedDelaySec = "30min";
      };
      Install.WantedBy = [ "timers.target" ];
    };
  };
}
