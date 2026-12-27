# Poste sans NixOS : module home-manager seul, toutes les options.
{
  module = { ... }: {
    home.username     = "moi";
    home.stateVersion = "26.11";
    nixpkgs.config.allowUnfree = true;

    shincraft = {
      home-config = {
        git = { enable = true; user = { name = "Moi"; email = "moi@mondomaine.fr"; }; };
        ssh = {
          enable    = true;
          listAlias.ancien = { hostname = "192.168.1.11"; user = "root"; port = 22; };
        };
        vscode.enable   = true;
        chromium.enable = true;
        kube.enable     = true;
        nodejs.enable   = true;
        java.enable     = true;
        database.enable = true;
      };
      gui = {
        enable = true;
        pkgs = {
          game.enable    = true;
          art.enable     = true;
          "3d".enable    = true;
          audio.enable   = true;
          video.enable   = true;
          android.enable = true;
        };
      };
      shell = {
        vim.enable    = true;
        nixvim.enable = true;
        tmux.enable   = true;
        weatherCity   = "Testville";
        zsh = {
          enable        = true;
          powerlevel10k = { enable = true; setupInstantPrompt = true; };
        };
      };
      tools = {
        hack.enable           = true;
        virtualisation.docker = true;
      };
    };
  };

  checks = { config, pkgs, lib }:
    let
      zshrc    = config.programs.zsh.initContent;
      avant    = a: b: let p = lib.splitString b zshrc; in lib.length p > 1 && lib.hasInfix a (lib.head p);
      installe = n: lib.any (p: lib.getName p == n) config.home.packages;
    in {
      dossierPersonnel = config.home.homeDirectory == "/home/moi";
      pilotesGpu       = config.targets.genericLinux.gpu.enable;
      overlay          = pkgs ? openjdk7;
      gitUtilisateur   = config.programs.git.settings.user.email == "moi@mondomaine.fr";
      sshAliasAncien   = let v = config.programs.ssh.settings.ancien; in (v.data or v).HostName == "192.168.1.11";
      vscodeActif      = config.programs.vscode.enable;
      editeurNvim      = config.home.sessionVariables.EDITOR == "nvim" && config.programs.zsh.shellAliases.vim == "nvim";
      # gui.enable vu par home-config, puis chaque catégorie
      paquetsGui       = lib.all installe [ "dbeaver-bin" "freelens" "firefox" "wesnoth" "krita" "freecad" "audacity" "obs-studio" "better-adb-sync" ];
      paquetsOutils    = lib.all installe [ "dive" "nmap" "restic" ];
      zshKubeDocker    = lib.all (p: lib.elem p config.programs.zsh.oh-my-zsh.plugins) [ "git" "kubectl" "docker" ]
                         && avant "source $ZSH/oh-my-zsh.sh" "compdef kubecolor=kubectl";
      # zshrc.sh se termine par `exec tmux` : tout ce qui compte est chargé avant
      ordreZsh         = lib.all (a: avant a "-zshrc.sh")
                           [ "p10k-instant-prompt.zsh" "oh-my-zsh.sh" "alias -- " "powerlevel10k.zsh-theme" "fzf-tab.plugin.zsh" "auto-notify.zsh" "export CITY=Testville" ];
      historiqueZsh    = config.programs.zsh.history.save == 5000000;
      tmux             = lib.all (s: lib.hasInfix s config.programs.tmux.extraConfig)
                           [ ''@tmux-weather-location "Testville"'' "kubectx.tmux" ];
    };
}
