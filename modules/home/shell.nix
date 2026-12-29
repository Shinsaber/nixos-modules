{ config, lib, pkgs, packages, ... }:

let
  cfg    = config.shincraft.shell;
  zsh    = import ../general/shell/zsh/common.nix { inherit pkgs lib; inherit (cfg) weatherCity; };
  kube   = config.shincraft.home-config.kube.enable;
  docker = config.shincraft.tools.virtualisation.docker;
in
with lib;
{
  options.shincraft.shell = import ../general/options/shell.nix { inherit lib; };

  config = mkMerge [
    {
      home.packages = import ../general/shell/package-list.nix pkgs;
    }

    (mkIf cfg.vim.enable {
      home.packages = [ (import ../general/shell/vim/package.nix pkgs) ];
      home.sessionVariables.EDITOR = "vim";
    })

    (mkIf cfg.nixvim.enable {
      home.packages = [ (if cfg.nixvim.light then packages.nixvim-light else packages.nixvim) ];
      # Prioritaire sur shell.vim (100)
      home.sessionVariables.EDITOR = mkOverride 90 "nvim";
      programs.zsh.shellAliases.vim = "nvim";
    })

    (mkIf cfg.tmux.enable {
      services.playerctld.enable = true;
      programs.tmux = {
        enable      = true;
        clock24     = true;
        extraConfig = import ../general/shell/tmux/extra-config.nix {
          inherit pkgs lib kube;
          inherit (cfg) weatherCity;
        };
      };
      programs.zsh.initContent = mkOrder 580 "source ${../general/shell/tmux/ssh-window-name.zsh}\n";
    })

    (mkIf cfg.zsh.enable {
      home.packages = zsh.packages;
      programs.zsh = {
        enable                    = true;
        dotDir                    = config.home.homeDirectory;
        # Ubuntu lance compinit dans /etc/zsh/zshrc : une seule fois suffit, dans ~/.zshrc
        envExtra                  = "skip_global_compinit=1\n";
        autosuggestion.enable     = true;
        syntaxHighlighting.enable = true;
        history = {
          size = mkDefault zsh.histSize;
          save = mkDefault zsh.histSize;
          path = "${config.home.homeDirectory}/.zsh_history";
        };
        shellAliases = mkMerge [
          zsh.shellAliases
          (mkIf kube zsh.kube.shellAliases)
        ];
        oh-my-zsh = {
          enable  = true;
          plugins = mkMerge [
            zsh.plugins
            (mkIf kube   zsh.kube.plugins)
            (mkIf docker zsh.docker.plugins)
          ];
          # Équivalent de `ohMyZsh.customPkgs` de NixOS
          custom  = "${pkgs.symlinkJoin { name = "oh-my-zsh-custom"; paths = zsh.customPkgs; }}/share/zsh";
        };
        # Même ordre que sous NixOS. Repères de home-manager : oh-my-zsh (et compinit) 800,
        # alias 1100, coloration 1200.
        initContent = mkMerge [
          (mkIf (cfg.zsh.powerlevel10k.enable && cfg.zsh.powerlevel10k.setupInstantPrompt)
            (mkOrder 590 zsh.instantPrompt))
          (mkIf kube (mkOrder 1000 zsh.kube.init))
          (mkOrder 1300 zsh.anyNixShell)
          (mkIf cfg.zsh.powerlevel10k.enable (mkOrder 1310 zsh.powerlevel10k))
          (mkOrder 1320 zsh.fzfTabForgit)
          (mkOrder 1400 zsh.rc)
        ];
      };
    })
  ];
}
