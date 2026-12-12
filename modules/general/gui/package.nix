{ config, lib, pkgs, ... }:

let cfg = config.shincraft.gui;
in
with lib;
with types;
{
  config = mkMerge [
    (mkIf cfg.enable
      {
        environment.systemPackages = with pkgs; [
          thunderbird
          onlyoffice-desktopeditors
          calibre
          pinta
          imagemagick
          #pdfsam-basic
          #pdfslicer
          keepassxc
          #alacritty

          clementine
          vlc
          mpv
          #mplayer
          smplayer
          yt-dlp

          wine
          #anydesk
          #barrier
          ntfs3g
          nextcloud-client
        ];
        programs.xwayland.enable = true;
        programs.firefox.enable = true;
      }
    )

    (mkIf cfg.pkgs.android.enable
      {
        environment.systemPackages = with pkgs; [
          better-adb-sync
        ];
        virtualisation.waydroid.enable = true;
      }
    )
    (mkIf cfg.pkgs.game.enable
      {
        programs.steam.enable = true;
        environment.systemPackages = with pkgs; [
          wesnoth
          appimage-run
          discord
        ];
      }
    )

    (mkIf cfg.pkgs.art.enable
      {
        environment.systemPackages = with pkgs; [
          krita
          gimp
          darktable
          inkscape
        ];
        # Pilote des tablettes XP-Pen : version 3 pour les anciens modèles (G430), xppen_4 sinon
        programs.xppen = {
          enable  = true;
          package = mkDefault pkgs.xppen_3;
        };
      }
    )

    (mkIf cfg.pkgs."3d".enable
      {
        environment.systemPackages = with pkgs; [
          #cura
          freecad
        ];
      }
    )

    (mkIf cfg.pkgs.audio.enable
      {
        environment.systemPackages = with pkgs; [
          audacity
          picard
        ];
      }
    )

    (mkIf cfg.pkgs.video.enable
      {
        environment.systemPackages = with pkgs; [
          mkvtoolnix
          mkvtoolnix-cli
          makemkv
          obs-studio
          #openshot-qt
          #olive-editor
          shotcut
          aegisub
          kodi
          ffmpeg
          davinci-resolve
        ];
      }
    )
 ];
}
