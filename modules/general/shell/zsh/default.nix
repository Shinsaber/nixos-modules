{ config, lib, pkgs, ... }:

let
  cfg    = config.shincraft.shell.zsh;
  common = import ./common.nix { inherit pkgs lib; inherit (config.shincraft.shell) weatherCity; };
  # Outils installés par d'autres options : leurs plugins et alias ne sont générés que s'ils sont présents
  kube   = lib.any (u: u.home-config.kube.enable) (lib.attrValues config.shincraft.users);
  docker = config.virtualisation.docker.enable || config.virtualisation.docker.rootless.enable;
in
with lib;
with types;
{
  config = mkMerge [
    (mkIf cfg.enable {
      programs.command-not-found.enable = true;
      environment.systemPackages = common.packages;
      programs.zsh = {
        enable = true;
        autosuggestions.enable = true;
        enableCompletion = true;
        # HISTSIZE et SAVEHIST : avec le seul HISTSIZE, le fichier serait tronqué
        histSize = mkDefault common.histSize;
        syntaxHighlighting.enable = true;
        promptInit = common.anyNixShell;

        shellAliases = common.shellAliases;

        ohMyZsh = {
          enable = true;
          inherit (common) plugins customPkgs;
        };
      };
      environment.etc.zshrc.text = common.rc;

      # Set as user shell.
      users = {
        defaultUserShell = pkgs.zsh;
      };
    })

    # Kubernetes : outils installés par home-manager (home-config.kube.enable d'au moins un utilisateur)
    (mkIf (cfg.enable && kube) {
      programs.zsh = {
        ohMyZsh.plugins      = common.kube.plugins;
        shellAliases         = common.kube.shellAliases;
        interactiveShellInit = mkAfter common.kube.init;
      };
    })

    (mkIf (cfg.enable && docker) {
      programs.zsh.ohMyZsh.plugins = common.docker.plugins;
    })

    (mkIf cfg.powerlevel10k.enable {
      programs.zsh.promptInit = common.powerlevel10k;
    })

    (mkIf cfg.enable {
      programs.zsh.promptInit = common.fzfTabForgit;
    })

    (mkIf (cfg.powerlevel10k.enable && cfg.powerlevel10k.setupInstantPrompt) {
      programs.zsh.interactiveShellInit = common.instantPrompt;
    })
  ];
}
