{
  jwilgerInputs,
  lib,
  pkgs,
  ...
}:
let
  inherit (pkgs.stdenv.hostPlatform) isLinux system;
in
{
  imports = [
    (import ./chatgpt.nix)
    (import ./claude-desktop.nix)
    (import ./computer-control-probe.nix)
    (import ./hyprland.nix)
    (import ./nignite.nix)
    (import ./noctalia.nix)
    (import ./onepassword.nix)
    (import ./spotify.nix)
    (import ./slack.nix)
    (import ./vlc.nix)
    (import ./zoom.nix)
    (import ./packages.nix)
    (import ./t14-audio.nix)
    (import ./obs-studio.nix)
    (import ./obsbot.nix)
  ];

  home.packages = lib.optionals isLinux [ jwilgerInputs.rex-rune.packages.${system}.rex-rune ];
}
