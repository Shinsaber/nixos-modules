# Contenu de la configuration zsh, partagé entre le module NixOS (./default.nix) et modules/home :
# seule la façon de le brancher diffère (`programs.zsh` n'a pas les mêmes options des deux côtés).
{ pkgs, lib, weatherCity }:

{
  packages = with pkgs; [
    bat
    fd
    ripgrep
    fzf
    libnotify
    difftastic
    # Complétion de forgit (share/zsh/site-functions) ; le plugin est chargé par promptInit
    zsh-forgit
  ];

  histSize = 5000000;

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

  # helm, kubectl, terraform et docker : `kube` et `docker` ci-dessous, si l'outil est installé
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
    (callPackage ./plugin/zsh-autopair.nix { })
    zsh-you-should-use
  ];

  kube = {
    plugins      = [ "helm" "kubectl" "terraform" ];
    shellAliases = {
      kctx    = "kubectx";
      kns     = "kubens";
      kubectl = "kubecolor";
    };
    # Après oh-my-zsh, dont le plugin kubectl déclare la complétion. Testé à l'ouverture du
    # shell : sur le même host, un autre utilisateur peut ne pas avoir kubectl.
    init         = ''
      (( $+_comps[kubectl] )) && compdef kubecolor=kubectl
    '';
  };

  docker.plugins = [ "docker" ];

  # Invite : après oh-my-zsh
  anyNixShell   = ''
    ${pkgs.any-nix-shell}/bin/any-nix-shell zsh | source /dev/stdin
  '';
  powerlevel10k = ''
    source ${pkgs.zsh-powerlevel10k}/share/zsh-powerlevel10k/powerlevel10k.zsh-theme
    source ${./p10k.zsh}
  '';
  instantPrompt = ''
    source ${./p10k-instant-prompt.zsh}
  '';
  fzfTabForgit  = ''
    source ${pkgs.zsh-fzf-tab}/share/fzf-tab/fzf-tab.plugin.zsh
    # forgit de nixpkgs : installé hors de share/zsh/plugins, donc pas chargeable comme plugin oh-my-zsh
    source ${pkgs.zsh-forgit}/share/zsh/zsh-forgit/forgit.plugin.zsh
  '';

  # Fin du zshrc
  rc = ''
    ${lib.optionalString (weatherCity != null)
      "export CITY=${lib.escapeShellArg weatherCity}"}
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
}
