{ config, lib, pkgs, ... }:

let
  cfg = config.shincraft.tools;
in
with lib;
{
  # `tools.virtualisation.docker` est déclaré par ../general/users/home.nix
  options.shincraft.tools.hack.enable = mkEnableOption "Activate hacking tools set (Wireshark: install it from the distribution)";

  config = mkIf cfg.hack.enable {
    home.packages = import ../general/tools/hack/package-list.nix pkgs;
  };
}
