{ config, lib, pkgs, ... }:

let
  cfg = config.shincraft.shell.zsh;
  # Outils installés par d'autres options : leurs plugins et alias ne sont générés que s'ils sont présents
  kube   = lib.any (u: u.home-config.kube.enable) (lib.attrValues config.shincraft.users);
  docker = config.virtualisation.docker.enable || config.virtualisation.docker.rootless.enable;
in
with lib;
with types;
{
  config = mkMerge [
    (mkIf cfg.enable {
      nixpkgs.overlays = [
        (self: super: {
          zsh-autopair            = super.callPackage ./plugin/zsh-autopair.nix { };
        })
      ];

      programs.command-not-found.enable = true;
      environment.systemPackages = with pkgs; [
        bat
        fd
        ripgrep
        fzf
        libnotify
        difftastic
        # Complétion de forgit (share/zsh/site-functions) ; le plugin est chargé par promptInit
        zsh-forgit
      ];
      programs.zsh = {
        enable = true;
        autosuggestions.enable = true;
        enableCompletion = true;
        # HISTSIZE et SAVEHIST : avec le seul HISTSIZE, le fichier serait tronqué
        histSize = mkDefault 5000000;
        syntaxHighlighting.enable = true;
        promptInit = ''
          ${pkgs.any-nix-shell}/bin/any-nix-shell zsh | source /dev/stdin
        '';

        shellAliases = {
          history = "history -t '%d/%m/%Y-%H:%M'";
          l   ="ls -Ah";
          la  ="ls -ah";
          ll  ="ls -lh";
          lla ="ls -lah";
          rm  ="rm -i";
          cp  ="cp -i";
          mv  ="mv -i";

          ls   ="ls --color=tty";
          grep = "grep --color=auto";
          cat  = "bat";
          vi   = "vim";
          v    = "vim";
        };

        ohMyZsh = {
          enable = true;
          # helm, kubectl, terraform et docker : ajoutés par les blocs plus bas si l'outil est installé
          plugins = [
            "git"
            "sudo"
            "autopair"
            "you-should-use"
            "colored-man-pages"
            "command-not-found"
            "zsh-interactive-cd"
            "history-substring-search"
          ];
          customPkgs = with pkgs; [
            zsh-autopair
            zsh-you-should-use
          ];
        };
      };
      environment.etc.zshrc.text = ''
        ${optionalString (config.shincraft.shell.weatherCity != null)
          "export CITY=${escapeShellArg config.shincraft.shell.weatherCity}"}
        # Avant zshrc.sh, qui se termine par `exec tmux`
        source ${./plugin/auto-notify.zsh}
        source ${./fzf-tab.zsh}
        source ${./plugin/jq-repl.zsh}
        source ${./plugin/directory-history.zsh}
        source ${./zshrc.sh}
        source ${./fzf.sh}
        source ${pkgs.fzf}/share/fzf/key-bindings.zsh
        source ${pkgs.fzf}/share/fzf/completion.zsh
      '';

      # Set as user shell.
      users = {
        defaultUserShell = pkgs.zsh;
      };
    })

    # Kubernetes : outils installés par home-manager (home-config.kube.enable d'au moins un utilisateur)
    (mkIf (cfg.enable && kube) {
      programs.zsh = {
        ohMyZsh.plugins = [ "helm" "kubectl" "terraform" ];
        shellAliases = {
          kctx    = "kubectx";
          kns     = "kubens";
          kubectl = "kubecolor";
        };
        # Après oh-my-zsh, dont le plugin kubectl déclare la complétion. Testé à l'ouverture du
        # shell : sur le même host, un autre utilisateur peut ne pas avoir kubectl.
        interactiveShellInit = mkAfter ''
          (( $+_comps[kubectl] )) && compdef kubecolor=kubectl
        '';
      };
    })

    (mkIf (cfg.enable && docker) {
      programs.zsh.ohMyZsh.plugins = [ "docker" ];
    })

    (mkIf cfg.powerlevel10k.enable {
      programs.zsh.promptInit = ''
        source ${pkgs.zsh-powerlevel10k}/share/zsh-powerlevel10k/powerlevel10k.zsh-theme
        source ${./p10k.zsh}
      '';
    })

    (mkIf cfg.enable {
      programs.zsh.promptInit = ''
        source ${pkgs.zsh-fzf-tab}/share/fzf-tab/fzf-tab.plugin.zsh
        # forgit de nixpkgs : installé hors de share/zsh/plugins, donc pas chargeable comme plugin oh-my-zsh
        source ${pkgs.zsh-forgit}/share/zsh/zsh-forgit/forgit.plugin.zsh
      '';
    })

    (mkIf (cfg.powerlevel10k.enable && cfg.powerlevel10k.setupInstantPrompt) {
      programs.zsh.interactiveShellInit = ''
        source ${./p10k-instant-prompt.zsh}
      '';
    })
  ];
}
