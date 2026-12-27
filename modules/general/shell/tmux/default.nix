{ config, lib, pkgs, ... }:
let
  cfg = config.shincraft.shell;
  # Même condition que pour les plugins et alias de zsh
  kube = lib.any (u: u.home-config.kube.enable) (lib.attrValues config.shincraft.users);
in
with lib;
{
  config = mkMerge [
    (mkIf cfg.tmux.enable {
      services.playerctld.enable = true;
      # Sans effet si zsh n'est pas activé
      programs.zsh.interactiveShellInit = "source ${./ssh-window-name.zsh}\n";
      programs.tmux = {
        enable = true;
        clock24 = true;
        extraConfig = import ./extra-config.nix {
          inherit pkgs lib kube;
          inherit (cfg) weatherCity;
        };
      };
    })
  ];
}
