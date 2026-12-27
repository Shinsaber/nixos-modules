# Configuration home-manager d'un utilisateur. Importée par le module NixOS (./default.nix) et,
# hors NixOS, par modules/home : ne rien lire ici de la configuration NixOS (`osConfig`).
{ config, lib, pkgs, unstable, ... }:
with lib;
with types;
let
  cfg = config.shincraft.home-config;
  vscodeConfig = (import ./vscodium.nix){pkgs = unstable;};

  # Conversion des alias SSH de l'ancien format home-manager (`programs.ssh.matchBlocks`,
  # clés en camelCase) vers `programs.ssh.settings` (directives OpenSSH).
  # Les clés déjà au format OpenSSH (ex. `HostName`) sont conservées telles quelles.
  sshLegacyKeys = {
    hostname            = "HostName";
    user                = "User";
    port                = "Port";
    identityFile        = "IdentityFile";
    identitiesOnly      = "IdentitiesOnly";
    identityAgent       = "IdentityAgent";
    proxyCommand        = "ProxyCommand";
    proxyJump           = "ProxyJump";
    forwardAgent        = "ForwardAgent";
    forwardX11          = "ForwardX11";
    forwardX11Trusted   = "ForwardX11Trusted";
    localForwards       = "LocalForward";
    remoteForwards      = "RemoteForward";
    dynamicForwards     = "DynamicForward";
    serverAliveInterval = "ServerAliveInterval";
    serverAliveCountMax = "ServerAliveCountMax";
    sendEnv             = "SendEnv";
    setEnv              = "SetEnv";
    compression         = "Compression";
    checkHostIP         = "CheckHostIP";
    certificateFile     = "CertificateFile";
    addressFamily       = "AddressFamily";
    addKeysToAgent      = "AddKeysToAgent";
    hashKnownHosts      = "HashKnownHosts";
    userKnownHostsFile  = "UserKnownHostsFile";
    controlMaster       = "ControlMaster";
    controlPath         = "ControlPath";
    controlPersist      = "ControlPersist";
    kexAlgorithms       = "KexAlgorithms";
  };
  sshAliasToSettings = alias:
    let
      extraOptions = alias.extraOptions or {};
      header =
        if alias ? match then { header = "Match ${alias.match}"; }
        else if alias ? host then { header = "Host ${alias.host}"; }
        else {};
      renamed = mapAttrs' (key: value: nameValuePair (sshLegacyKeys.${key} or key) value)
        (removeAttrs alias [ "extraOptions" "match" "host" ]);
    in
    header // renamed // extraOptions;
in
{
  options.shincraft = {
    home-config = import ../options/home-config.nix { inherit lib; };
    gui.enable  = mkEnableOption "Install the GUI tools of the enabled home-config options";
    tools.virtualisation.docker = mkEnableOption "Install the tools that go with Docker (the daemon is provided by the system)";
  };

  config = {
    # Let Home Manager install and manage itself.
    programs.home-manager.enable = true;

    home.sessionPath = [
      #"$HOME/.local/bin"
    ];

    home.sessionVariables = {
      #FOO = "BAR";
      #BAR = "${config.home.sessionVariables.FOO} World!";
    };

    home.packages = with pkgs; mkMerge 
    [
      cfg.packages
      (mkIf cfg.kube.enable [
        kubecm
        kubectl
        kubecolor
        kubectx
        kube-bench
        stern
        #kubernetes-helm
        (wrapHelm kubernetes-helm {
          plugins = with pkgs.kubernetes-helmPlugins; [
            #helm-secrets
            helm-diff
            helm-git
          ];
        })
        helmfile
        azure-cli
        terraform
        (grafana-loki.overrideAttrs (oldAttrs: {
            subPackages = [ "cmd/logcli" ];
            preFixup = "";
          }))
      ])
      (mkIf ( cfg.kube.enable && config.shincraft.gui.enable ) [
        freelens
        jet-pilot
      ])
      (mkIf ( cfg.database.enable && config.shincraft.gui.enable ) [
        dbeaver-bin
      ])
      (mkIf cfg.nodejs.enable [
        nodejs
        yarn
      ])
      (mkIf config.shincraft.tools.virtualisation.docker [ 
        dive
      ])
      (mkIf cfg.java.enable [ 
        sbt
      ])
      [
      ]
    ];

    programs = {
      java.enable = cfg.java.enable;
      btop = {
        enable = true;
        settings = {
          # https://github.com/aristocratos/btop#configurability
          color_theme = "Default";
          theme_background = false;
        };
      };
      difftastic = {
        enable = true;
        git.enable = true;
      };
      delta = {
        enable = false;
        options = {
          decorations = {
            commit-decoration-style = "bold yellow box ul";
            file-decoration-style = "none";
            file-style = "bold yellow box";
            hunk-header-decoration-style = "yellow box";
          };
          line-number = {
            line-numbers = true;
            line-numbers-right-style = "cyan";
            line-numbers-left-style = "cyan";
            line-numbers-zero-style = "#cccccc";
            line-numbers-minus-style = "bold #aa0000";
            line-numbers-plus-style = "bold #00aa00";
          };
          side-by-side = true;
          features = "decorations line-number";
          whitespace-error-style = "22 reverse";
        };
      };
      vscode = (mkIf cfg.vscode.enable vscodeConfig);
      git = (mkIf cfg.git.enable {
        # package = pkgs.gitAndTools.gitFull;
        enable = cfg.git.enable;
        settings = {
          user = {
            name  = cfg.git.user.name;
            email = cfg.git.user.email;
          };
          alias = {
            co = "checkout";
            c  = "commit";
            ca = "commit --amend";
            s  = "status";
            st = "status";
            b  = "branch";
            p  = "pull --rebase";
            pu = "push";
          };
          init.defaultBranch = "main";
          core.pager = "bat --paging=always";
          #protocol.keybase.allow = "always";
          #credential.helper = "store --file ~/.git-credentials";
          pull.rebase = "false";
        };
        ignores = [ "*~" "*.swp" ];
      });
      ssh = (mkIf cfg.ssh.enable {
        enable = true;
        # Les anciennes valeurs par défaut de home-manager sont reprises explicitement dans "*"
        enableDefaultConfig = false;
        settings = mkMerge [
          {
            "*" = {
              ForwardAgent        = false;
              AddKeysToAgent      = "no";
              Compression         = true;
              ServerAliveInterval = 0;
              ServerAliveCountMax = 3;
              HashKnownHosts      = false;
              UserKnownHostsFile  = "~/.ssh/known_hosts";
              ControlMaster       = "auto";
              ControlPath         = "~/.ssh/master-%r@%n:%p";
              ControlPersist      = "10m";
            };
          }
          (mapAttrs (_: sshAliasToSettings) cfg.ssh.listAlias)
        ];
      });
      chromium = (mkIf cfg.chromium.enable {
        enable = true;
      });
    };
  };
}
