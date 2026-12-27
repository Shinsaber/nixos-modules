# Applications graphiques. Le bureau lui-même (Plasma, écran de connexion, PipeWire, Bluetooth,
# impression) vient de la distribution.
{ config, lib, pkgs, ... }:

let
  cfg  = config.shincraft.gui;
  list = import ../general/gui/package-list.nix pkgs;
in
with lib;
{
  # `gui.enable` est déclaré par ../general/users/home.nix
  options.shincraft.gui.pkgs = import ../general/options/gui-pkgs.nix { inherit lib; };

  config = mkMerge [
    (mkIf cfg.enable {
      home.packages = list.base ++ (with pkgs; [
        firefox
        libnotify
        xclip
        wl-clipboard
        openmoji-color
        nerd-fonts.fira-code
      ]);
      fonts.fontconfig = {
        enable       = true;
        defaultFonts = {
          monospace = [ "FiraCode Nerd Font" ];
          emoji     = [ "OpenMoji Color" ];
        };
      };
      # Shell, et session graphique pour les applications lancées depuis le menu
      home.sessionVariables.NIXOS_OZONE_WL         = "1";
      systemd.user.sessionVariables.NIXOS_OZONE_WL = "1";
    })
    (mkIf cfg.pkgs.android.enable { home.packages = list.android; })
    (mkIf cfg.pkgs.game.enable    { home.packages = list.game; })
    (mkIf cfg.pkgs.art.enable     { home.packages = list.art; })
    (mkIf cfg.pkgs."3d".enable    { home.packages = list."3d"; })
    (mkIf cfg.pkgs.audio.enable   { home.packages = list.audio; })
    (mkIf cfg.pkgs.video.enable   { home.packages = list.video; })
  ];
}
