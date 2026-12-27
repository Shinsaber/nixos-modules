{ config, lib, pkgs, ... }:
let
  cfg = config.shincraft.shell.vim;
  #markdown-preview-nvim-bin = pkgs.callPackage ./markdown-preview-nvim-bin.nix {  };
  #markdown-preview-nvim = pkgs.vimPlugins.markdown-preview-nvim.overrideAttrs (old: {
  #  postInstall = ''
  #    mkdir $target/app/bin
  #    ln -s ${markdown-preview-nvim-bn}/bin/markdown-preview-linux $target/app/bin/markdown-preview-linux
  #  '';
  #});
in
with lib;
{
  config = mkMerge [
    (mkIf cfg.enable {
      environment.variables = { EDITOR = "vim"; };

      environment.systemPackages = [ (import ./package.nix pkgs) ];
    })
  ];
}
