# Module home-manager pour une machine qui n'est pas sous NixOS (Ubuntu…) : voir docs/home-manager.md.
# Reprend les options `shincraft.*` qui ne demandent pas les droits root ; le contenu est partagé
# avec modules/general, seul le branchement est ici.
{ config, lib, ... }:

with lib;
{
  imports =
  [
    ../../packages
    ../general/users/home.nix
    ./shell.nix
    ./gui.nix
    ./tools.nix
  ];

  config = {
    home.homeDirectory = mkDefault "/home/${config.home.username}";

    # Chemins de la distribution (XDG, terminfo, complétions) et pilotes graphiques de Nix
    targets.genericLinux.enable = mkDefault true;
  };
}
