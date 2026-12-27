# Poste de travail : GUI complète, shell, outils, deux utilisateurs.
{
  module = { ... }: {
    networking.hostName = "poste";
    fileSystems."/" = { device = "/dev/disk/by-label/root"; fsType = "ext4"; };
    boot.loader.grub.device = "/dev/sda";

    shincraft = {
      gui = {
        enable           = true;
        keyboard.variant = "";
        plasma           = { enable = true; kdeconnect = true; };
        pkgs = {
          game.enable    = true;
          art.enable     = true;
          "3d".enable    = true;
          audio.enable   = true;
          video.enable   = true;
          android.enable = true;
        };
      };
      system.kanata.enable = true;
      system.ssh = { enable = true; keyTypes = [ "ssh-ed25519" "ssh-rsa" ]; };
      shell = {
        zsh = {
          enable        = true;
          powerlevel10k = { enable = true; setupInstantPrompt = true; };
        };
        nixvim.enable = true;
        tmux.enable   = true;
        weatherCity   = "Testville";
      };
      tools = {
        hack.enable    = true;
        ia.llama       = true;
        virtualisation = { docker = true; libvirt = true; virtualbox = true; };
      };
      users = {
        moi = {
          user-config = {
            extraGroups            = [ "wheel" ];
            sopsPassword           = true;
            openssh.authorizedKeys = [ "ssh-ed25519 AAAATEST moi@poste" ];
          };
          home-config = {
            git = { enable = true; user = { name = "Moi"; email = "moi@mondomaine.fr"; }; };
            ssh = {
              enable    = true;
              listAlias = {
                srv    = { HostName = "192.168.1.10"; User = "root"; };
                ancien = { hostname = "192.168.1.11"; user = "root"; port = 22; };
              };
            };
            vscode.enable   = true;
            chromium.enable = true;
            kube.enable     = true;
            nodejs.enable   = true;
            java.enable     = true;
            database.enable = true;
          };
        };
        autre.user-config = {
          uid                    = 1001;
          hashedPasswordFile     = "/var/lib/secrets/autre";
          # Clé précédée d'options : son type est quand même reconnu
          openssh.authorizedKeys = [ ''from="192.168.1.0/24" ssh-rsa AAAATEST autre@ancien'' ];
        };
      };
    };
  };

  checks = { config, pkgs, lib, extendModules }:
    let
      hm = config.home-manager.users.moi;
      # home-manager range chaque bloc de `programs.ssh.settings` dans un nœud de DAG (`data`)
      sshBlock = name: let v = hm.programs.ssh.settings.${name}; in v.data or v;
    in {
      xkbVariantVide   = config.services.xserver.xkb.layout == "fr" && config.services.xserver.xkb.variant == "";
      pipewireParDefaut = config.services.pipewire.enable && !(config.services ? pulseaudio && config.services.pulseaudio.enable);
      kanataTousClaviers = config.services.kanata.keyboards.internalKeyboard.devices == [];
      waydroidSansCage = config.virtualisation.waydroid.enable && !(config.systemd.services ? cage-tty);
      xppenG430        = config.programs.xppen.enable && lib.getName config.programs.xppen.package == "xppen_3";
      splashBootDansOverlay = pkgs ? splash-boot;
      editeurNvim      = config.environment.variables.EDITOR == "nvim";
      cityDansZshrc    = lib.hasInfix "export CITY=Testville" config.environment.etc.zshrc.text;
      meteoDansTmux    = lib.hasInfix ''@tmux-weather-location "Testville"'' config.programs.tmux.extraConfig;
      fzfTabCharge     = lib.hasInfix "fzf-tab" config.programs.zsh.promptInit;
      # kube (utilisateur moi) et docker : plugins, alias, et compdef après le chargement d'oh-my-zsh
      zshKubeDocker    = lib.all (p: lib.elem p config.programs.zsh.ohMyZsh.plugins) [ "helm" "kubectl" "terraform" "docker" ]
                         && config.programs.zsh.shellAliases.kubectl == "kubecolor"
                         && lib.hasInfix "compdef kubecolor=kubectl"
                              (lib.last (lib.splitString "source $ZSH/oh-my-zsh.sh" config.environment.etc.zshrc.text));
      # Barre et menu Kubernetes de tmux : présents avec un utilisateur kube, absents sinon
      tmuxKube         = lib.all (s: lib.hasInfix s config.programs.tmux.extraConfig) [ "catppuccin_status_kube" "kubectx.tmux" "MouseDown3StatusRight" ];
      tmuxSansKube     = let
                           c = (extendModules { modules = [ {
                             shincraft.users.moi.home-config.kube.enable = lib.mkForce false;
                           } ]; }).config.programs.tmux.extraConfig;
                         in lib.hasInfix "catppuccin_status_battery" c && !lib.any (s: lib.hasInfix s c) [ "kube" "Kube" ];
      # Chargé avant zshrc.sh, dont la dernière ligne remplace le shell par tmux
      autoNotify       = lib.hasInfix "auto-notify.zsh" (lib.head (lib.splitString "-zshrc.sh" config.environment.etc.zshrc.text));
      sshNomFenetre    = lib.hasInfix "ssh-window-name.zsh" config.environment.etc.zshrc.text
                         && lib.hasInfix "@ssh_host" config.programs.tmux.extraConfig;
      # Taille du fichier d'historique, et pas seulement de l'historique en mémoire
      historiqueZsh    = lib.hasInfix "SAVEHIST=5000000" config.environment.etc.zshrc.text;
      # Intégration fournie par fzf, après la liste de machines qui remplace la sienne
      fzfIntegration   = let z = lib.splitString "-fzf.sh" config.environment.etc.zshrc.text; in
                         lib.length z == 2
                         && lib.all (f: lib.hasInfix "/share/fzf/${f}.zsh" (lib.last z)) [ "key-bindings" "completion" ];
      # Chargés avant zshrc.sh, comme auto-notify
      zshMaison        = lib.all (f: lib.hasInfix "-${f}.zsh" (lib.head (lib.splitString "-zshrc.sh" config.environment.etc.zshrc.text)))
                           [ "fzf-tab" "jq-repl" "directory-history" ];
      dockerRootless   = config.virtualisation.docker.rootless.enable;
      libvirtAvecGui   = config.virtualisation.libvirtd.enable && config.programs.virt-manager.enable;
      motDePasseSops   = config.users.users.moi.hashedPasswordFile == config.sops.secrets."users/moi-password".path
                         && config.sops.secrets."users/moi-password".neededForUsers;
      motDePasseFichier = config.users.users.autre.hashedPasswordFile == "/var/lib/secrets/autre"
                          && !(config.sops.secrets ? "users/autre-password");
      clesSsh          = config.users.users.moi.openssh.authorizedKeys.keys == [ "ssh-ed25519 AAAATEST moi@poste" ];
      # RSA accepté explicitement : signatures SHA-2 seulement, 3072 bits minimum ; port ouvert sans allowFrom
      sshRsa           = let s = config.services.openssh; in
                         s.settings.PubkeyAcceptedAlgorithms == "ssh-ed25519,rsa-sha2-512,rsa-sha2-256"
                         && s.settings.RequiredRSASize == 3072 && s.openFirewall;
      uidDistincts     = config.users.users.moi.uid == 1000 && config.users.users.autre.uid == 1001;
      vscodeActif      = hm.programs.vscode.enable;
      sshAliasOpenssh  = (sshBlock "srv").HostName == "192.168.1.10";
      sshAliasAncien   = (sshBlock "ancien").HostName == "192.168.1.11" && (sshBlock "ancien").Port == 22;
      gitUtilisateur   = hm.programs.git.settings.user.email == "moi@mondomaine.fr";
    };
}
