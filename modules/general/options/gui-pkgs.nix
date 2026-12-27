# Options `shincraft.gui.pkgs`, partagées entre le module NixOS et le module home-manager (modules/home)
{ lib }:

with lib;
{
  game.enable    = mkEnableOption "Enable gui game package";
  art.enable     = mkEnableOption "Enable gui art package";
  "3d".enable    = mkEnableOption "Enable gui 3D package";
  audio.enable   = mkEnableOption "Enable gui audio package";
  video.enable   = mkEnableOption "Enable gui vidéo package";
  android.enable = mkEnableOption "Enable android package";
}
