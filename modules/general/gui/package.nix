{ config, lib, pkgs, ... }:

let
  cfg  = config.shincraft.gui;
  list = import ./package-list.nix pkgs;
in
with lib;
with types;
{
  config = mkMerge [
    (mkIf cfg.enable
      {
        environment.systemPackages = list.base;
        programs.xwayland.enable = true;
        programs.firefox.enable = true;
      }
    )

    (mkIf cfg.pkgs.android.enable
      {
        environment.systemPackages = list.android;
        virtualisation.waydroid.enable = true;
      }
    )
    (mkIf cfg.pkgs.game.enable
      {
        programs.steam.enable = true;
        environment.systemPackages = list.game;
      }
    )

    (mkIf cfg.pkgs.art.enable
      {
        environment.systemPackages = list.art;
        # Pilote des tablettes XP-Pen : version 3 pour les anciens modèles (G430), xppen_4 sinon
        programs.xppen = {
          enable  = true;
          package = mkDefault pkgs.xppen_3;
        };
      }
    )

    (mkIf cfg.pkgs."3d".enable
      {
        environment.systemPackages = list."3d";
      }
    )

    (mkIf cfg.pkgs.audio.enable
      {
        environment.systemPackages = list.audio;
      }
    )

    (mkIf cfg.pkgs.video.enable
      {
        environment.systemPackages = list.video;
      }
    )
 ];
}
