{ config, lib, pkgs, ... }:

# Une instance CloudCLI par projet. Chaque projet a son utilisateur Unix, son espace réseau (donc son propre
# localhost), son Docker rootless et son dossier, invisibles des autres projets.
let
  cfg      = config.shincraft.server.cloudcli;
  baseDir  = "/srv/cloudcli";
  projects = lib.attrValues cfg.projects;

  uidOf   = p: 2000 + p.id;
  hostIp  = p: "${cfg.networkPrefix}.${toString p.id}.1";
  guestIp = p: "${cfg.networkPrefix}.${toString p.id}.2";
  netns   = p: "cc-${p.name}";
  veth    = p: "cc-${toString p.id}";
  rootDir = p: "${baseDir}/${p.name}";
  homeDir = p: "${rootDir p}/home";
  tmpDir  = p: "${rootDir p}/tmp";
  dockerHost = p: "unix:///run/user/${toString (uidOf p)}/docker.sock";

  resolvConf = pkgs.writeText "cloudcli-resolv.conf" (lib.concatMapStrings (ip: "nameserver ${ip}\n") cfg.dns);

  # Commun à CloudCLI et au gestionnaire systemd de l'utilisateur (qui lance Docker) : même réseau, même /tmp,
  # et seul le dossier du projet est visible sous ${baseDir}
  isolation = p: {
    NetworkNamespacePath = "/run/netns/${netns p}";
    TemporaryFileSystem  = [ "${baseDir}:mode=0755" ];
    BindPaths            = [ (rootDir p) "${tmpDir p}:/tmp" ];
    BindReadOnlyPaths    = [ "${resolvConf}:/etc/resolv.conf" ];
    # Résolution de noms depuis l'espace réseau du projet, pas par le nscd de la machine
    InaccessiblePaths    = [ "-/run/nscd" ];
  };

  # Plugins fournis par ce module, désignés par leur nom dans les options `plugins`
  knownPlugins = lib.filterAttrs (_: lib.isDerivation) (pkgs.callPackage ./plugins.nix {});
  pluginDir    = p: "${homeDir p}/.claude-code-ui/plugins";
  # Sans doublons : la liste peut être définie à plusieurs endroits
  pluginsOf    = p: lib.unique (map (x: if lib.isString x then knownPlugins.${x} else x) p.plugins);
  # Monté en lecture seule à l'endroit où CloudCLI cherche les plugins (un lien symbolique y serait ignoré)
  pluginMount  = p: pkg: "${pkg}:${pluginDir p}/${lib.getName pkg}";

  perProject = f: lib.mkMerge (map f projects);
  published  = lib.filter (p: p.hostName != null) projects;
  # Un élément par domaine d'aperçu
  previews   = lib.concatMap (p: lib.mapAttrsToList (domain: port: { inherit p domain port; }) p.previews) projects;

  # Manifeste PWA du paquet, renommé : nom du raccourci créé sur un téléphone (Android)
  manifest = p: pkgs.runCommand "cloudcli-manifest-${p.name}.json" { nativeBuildInputs = [ pkgs.jq ]; } ''
    jq --arg nom ${lib.escapeShellArg p.appName} '.name = $nom | .short_name = $nom' \
      ${cfg.package}/lib/cloudcli/dist/manifest.json > $out
  '';

  blocked = lib.concatStringsSep ", " cfg.blockedNetworks;

  # Table propre au module, remplacée d'un bloc à chaque chargement : elle s'ajoute au pare-feu de la machine
  # (iptables ou nftables) sans dépendre de lui
  rules = ''
    table inet cloudcli {}
    delete table inet cloudcli
    table inet cloudcli {
      chain input {
        type filter hook input priority filter - 10; policy accept;
        iifname "cc-*" ct state established,related accept
        iifname "cc-*" drop
      }
      chain forward {
        type filter hook forward priority filter - 10; policy accept;
        oifname "cc-*" ct state established,related accept
        oifname "cc-*" drop
        iifname "cc-*" meta nfproto ipv6 drop
        ${lib.optionalString (cfg.dns != []) ''iifname "cc-*" ip daddr { ${lib.concatStringsSep ", " cfg.dns} } meta l4proto { tcp, udp } th dport 53 accept''}
        ${lib.concatMapStringsSep "\n        " (e: ''iifname "cc-*" ip daddr ${e.address} tcp dport ${toString e.port} accept'') cfg.allowedEndpoints}
        ${lib.optionalString (cfg.blockedNetworks != []) ''iifname "cc-*" ip daddr { ${blocked} } drop''}
      }
      # Les compilations Nix à empreinte fixe (téléchargements) ont le réseau de la machine, pas celui du
      # projet qui les demande : mêmes interdits pour les utilisateurs du démon Nix
      chain output {
        type filter hook output priority filter - 10; policy accept;
        # Jamais l'inverse (`skgid != … accept`) : un paquet sans propriétaire (fin d'une connexion déjà
        # fermée par le programme, réponse au ping) ne vérifie aucun des deux tests et serait jeté
        meta skgid ${toString config.ids.gids.nixbld} jump nix-build
      }
      chain nix-build {
        meta l4proto { tcp, udp } th dport 53 accept
        oifname "lo" drop
        ip6 daddr { fc00::/7, fe80::/10 } drop
        ${lib.optionalString (cfg.blockedNetworks != []) ''ip daddr { ${blocked} } drop''}
      }
      chain postrouting {
        type nat hook postrouting priority srcnat; policy accept;
        ip saddr ${cfg.networkPrefix}.0.0/16 oifname != "cc-*" oifname != "lo" masquerade
      }
    }
  '';
in
with lib;
with types;
{
  imports = [ ./voice.nix ];

  options.shincraft.server.cloudcli = {
    enable = mkEnableOption "Install CloudCLI (sessions Claude Code à distance), une instance isolée par projet";

    package = mkOption {
      type        = package;
      default     = pkgs.callPackage ./package.nix { claude-code = cfg.claudeCodePackage; };
      defaultText = literalExpression "pkgs.callPackage ./package.nix { claude-code = cfg.claudeCodePackage; }";
      description = "Paquet de CloudCLI";
    };

    claudeCodePackage = mkOption {
      type        = package;
      # Claude Code change chaque semaine et ne se met pas à jour seul sous Nix : unstable quand le module
      # est importé avec `nixosModules.general` (qui fournit l'argument `unstable`), stable sinon
      default     = (config._module.args.unstable or pkgs).claude-code;
      defaultText = literalExpression "unstable.claude-code";
      description = "Claude Code lancé par CloudCLI";
    };

    port = mkOption {
      type        = port;
      default     = 3001;
      description = "Port de CloudCLI dans l'espace réseau de chaque projet";
    };

    openFirewall = mkOption {
      type        = bool;
      default     = false;
      description = "Ouvrir le port 80 (accès depuis le reverse proxy, voir `shincraft.server.reverseProxies`)";
    };

    networkPrefix = mkOption {
      type        = strMatching "[0-9]+\\.[0-9]+";
      default     = "10.100";
      example     = "10.200";
      description = "Deux premiers octets des réseaux internes : le projet `id` a l'adresse `<préfixe>.<id>.2`";
    };

    dns = mkOption {
      type        = listOf str;
      default     = [ "1.1.1.1" "8.8.8.8" ];
      description = "Serveurs DNS IPv4 des projets (joignables même s'ils sont dans un réseau bloqué)";
    };

    blockedNetworks = mkOption {
      type        = listOf str;
      default     = [ "10.0.0.0/8" "172.16.0.0/12" "192.168.0.0/16" "169.254.0.0/16" "100.64.0.0/10" ];
      description = "Réseaux IPv4 que les projets ne peuvent pas joindre (compilations Nix de la machine comprises)";
    };

    allowedEndpoints = mkOption {
      type        = listOf (submodule {
        options = {
          address = mkOption {
            type        = strMatching "[0-9]{1,3}(\\.[0-9]{1,3}){3}";
            example     = "192.168.1.10";
            description = "Adresse IPv4 du service (une autre machine que celle-ci)";
          };
          port = mkOption {
            type        = port;
            example     = 443;
            description = "Port TCP du service";
          };
        };
      });
      default     = [];
      example     = [ { address = "192.168.1.10"; port = 443; } ];
      description = ''
        Services que tous les projets peuvent joindre malgré `blockedNetworks`, par exemple un serveur ntfy pour
        les notifications. Sur un reverse proxy, le port ouvert donne accès à tous ses sites : protéger les
        sites sensibles avec leur `allowFrom`. Les compilations Nix restent bloquées.
      '';
    };

    plugins = mkOption {
      type        = listOf (either (enum (attrNames knownPlugins)) package);
      default     = [];
      example     = [ "terminal" "project-stats" "claude-usage" ];
      description = ''
        Plugins CloudCLI de tous les projets (sauf ceux qui fixent leur propre liste) : nom d'un plugin fourni
        par le module (${concatStringsSep ", " (attrNames knownPlugins)}) ou paquet contenant le dossier d'un
        plugin. Construits par Nix et montés en lecture seule : ni mise à jour ni désinstallation depuis
        l'interface, qui peut seulement les désactiver.
      '';
    };

    projects = mkOption {
      default     = {};
      description = "Projets, par nom (aussi celui de l'utilisateur Unix)";
      type        = attrsOf (submodule ({ name, ... }: {
        options = {
          name = mkOption {
            type        = strMatching "[a-z][a-z0-9-]{0,27}";
            default     = name;
            readOnly    = true;
            description = "Nom du projet";
          };
          id = mkOption {
            type        = ints.between 1 254;
            description = "Numéro unique et définitif du projet : fixe son UID (2000 + id) et son adresse";
          };
          hostName = mkOption {
            type        = nullOr str;
            default     = null;
            example     = "site.dev.mondomaine.fr";
            description = ''
              Nom de domaine du projet (vhost nginx local servi en HTTP, HTTPS terminé par le reverse proxy).
              CloudCLI donne un terminal au premier visiteur qui crée le compte : réserver l'accès au VPN et
              créer le compte dès le premier démarrage. `null` : pas de vhost.
            '';
          };
          previews = mkOption {
            type        = attrsOf port;
            default     = {};
            example     = { "site-app.dev.mondomaine.fr" = 8000; };
            description = ''
              Domaines qui mènent à un port du projet (vhost nginx local servi en HTTP, HTTPS terminé par le reverse
              proxy), pour consulter une page ou une application lancée dans une session. Elle doit écouter sur
              `0.0.0.0` ; sans elle, le domaine répond 502. Les sessions connaissent ces adresses par la variable
              `CLOUDCLI_PREVIEWS`. Aucune authentification n'est ajoutée : réserver l'accès au VPN.
            '';
          };
          appName = mkOption {
            type        = str;
            default     = name;
            example     = "Mon site";
            description = "Nom de l'application dans le manifeste servi par le vhost (raccourci créé sur un téléphone)";
          };
          packages = mkOption {
            type        = listOf package;
            default     = [];
            example     = literalExpression "[ pkgs.go pkgs.nodejs_22 ]";
            description = "Outils disponibles dans les sessions du projet";
          };
          plugins = mkOption {
            type        = listOf (either (enum (attrNames knownPlugins)) package);
            default     = cfg.plugins;
            defaultText = literalExpression "config.shincraft.server.cloudcli.plugins";
            example     = [ "terminal" ];
            description = "Plugins CloudCLI du projet (voir `shincraft.server.cloudcli.plugins`)";
          };
          memoryMax = mkOption {
            type        = str;
            default     = "8G";
            description = "Mémoire maximale du projet, Docker compris";
          };
          cpuQuota = mkOption {
            type        = str;
            default     = "400%";
            description = "Processeur maximal du projet, Docker compris (100% = un cœur)";
          };
        };
      }));
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = allUnique (map (p: p.id) projects);
        message   = "shincraft.server.cloudcli : deux projets ont le même id.";
      }
      {
        assertion = allUnique (map (p: p.hostName) published ++ map (v: v.domain) previews);
        message   = "shincraft.server.cloudcli : un domaine est utilisé deux fois (hostName ou previews).";
      }
      {
        assertion = !config.virtualisation.docker.enable;
        message   = "shincraft.server.cloudcli : le Docker root (virtualisation.docker.enable) casserait l'isolation des projets.";
      }
    ];

    virtualisation.docker.rootless.enable = true;

    # CloudCLI ne transmet à ses plugins que PATH et HOME : sans cela, `docker` ne trouve pas le Docker du projet
    # dans le plugin terminal
    environment.extraInit = mkIf (projects != []) ''
      if [ -z "''${DOCKER_HOST:-}" ]; then
        case "''${HOME:-}" in
          ${concatMapStringsSep "\n    " (p: ''${homeDir p}) export DOCKER_HOST="${dockerHost p}" ;;'') projects}
        esac
      fi
    '';

    users.users = perProject (p: {
      ${p.name} = {
        isNormalUser   = true;
        uid            = uidOf p;
        group          = p.name;
        home           = homeDir p;
        createHome     = false;   # créé par tmpfiles, sous un dossier parent de root
        linger         = true;    # Docker démarre sans connexion
        hashedPassword = "!";
      };
    });
    users.groups = perProject (p: { ${p.name}.gid = uidOf p; });

    # Le dossier parent appartient à root : un chmod du projet sur son dossier ne l'ouvre pas aux autres
    systemd.tmpfiles.rules = [ "d ${baseDir} 0755 root root -" ] ++ concatMap (p: [
      "d ${rootDir p} 0710 root ${p.name} -"
      "d ${homeDir p} 0700 ${p.name} ${p.name} -"
      "d ${homeDir p}/projets 0700 ${p.name} ${p.name} -"
      "d ${tmpDir p} 0700 ${p.name} ${p.name} 10d"
      # Points de montage des plugins : sinon systemd les crée au démarrage du service, au nom de root
      "d ${homeDir p}/.claude-code-ui 0700 ${p.name} ${p.name} -"
      "d ${pluginDir p} 0700 ${p.name} ${p.name} -"
    ] ++ map (pkg: "d ${pluginDir p}/${getName pkg} 0700 ${p.name} ${p.name} -") (pluginsOf p)) projects;

    # Instructions chargées par toutes les sessions Claude Code de la machine
    environment.etc."claude-code/CLAUDE.md".text = ''
      # Environnement de cette machine

      - Réseau isolé, propre à ce projet : utiliser `localhost` et les ports habituels, sans conflit possible
        avec un autre projet.
      - Pour un port à consulter depuis un navigateur : écouter sur `0.0.0.0`, port 8000 à 8099.
      - Aperçus : la variable `CLOUDCLI_PREVIEWS` liste les adresses qui mènent à un port du projet, sous la forme
        `https://domaine=port`, séparées par des espaces. Pour montrer un résultat à l'utilisateur, lancer le
        serveur en arrière-plan sur un de ces ports, vérifier qu'il répond, puis donner l'adresse `https://domaine`
        (`localhost` ne lui est pas accessible). Un serveur de développement peut devoir autoriser ce domaine
        (`allowedHosts` de Vite…). Variable absente : aucun aperçu, le dire à l'utilisateur.
      - Docker est rootless et propre à ce projet. Pas de sudo.
      - Les autres projets et le réseau local ne sont pas joignables : ne pas chercher à contourner.
    '';

    boot.kernel.sysctl."net.ipv4.ip_forward" = mkDefault 1;

    environment.etc."cloudcli/firewall.nft".text = rules;

    # Sans cela, dhcpcd cherche un bail sur les interfaces des projets et leur ajoute adresses et routes
    networking.dhcpcd.denyInterfaces = [ "cc-*" ];

    networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall [ 80 ];

    services.nginx = mkIf (published != [] || previews != []) {
      enable       = true;
      virtualHosts = listToAttrs (map (v: nameValuePair v.domain {
        extraConfig    = "client_max_body_size 200m;";
        locations."/" = {
          proxyPass                = "http://${guestIp v.p}:${toString v.port}";
          proxyWebsockets          = true;
          # En-têtes recommandés, sauf le protocole : celui du navigateur (HTTPS), pas celui de ce vhost
          recommendedProxySettings = false;
          extraConfig              = ''
            proxy_set_header Host $host;
            proxy_set_header X-Real-IP $remote_addr;
            proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
            proxy_set_header X-Forwarded-Host $host;
            proxy_set_header X-Forwarded-Proto https;
          '';
        };
      }) previews ++ map (p: nameValuePair p.hostName {
        extraConfig    = "client_max_body_size 200m;";
        locations."/" = {
          proxyPass                = "http://${guestIp p}:${toString cfg.port}";
          proxyWebsockets          = true;
          recommendedProxySettings = true;
        };
        locations."= /manifest.json".alias = manifest p;
      }) published);
    };

    systemd.slices = perProject (p: {
      "user-${toString (uidOf p)}".sliceConfig = {
        MemoryMax = p.memoryMax;
        CPUQuota  = p.cpuQuota;
        TasksMax  = 8192;
      };
    });

    systemd.services = mkMerge [ {
      cloudcli-firewall = {
        description     = "Pare-feu des projets CloudCLI";
        wantedBy        = [ "multi-user.target" ];
        # Rechargé et non redémarré : un redémarrage entraînerait celui des espaces réseau, donc des sessions
        reloadIfChanged = true;
        serviceConfig   = {
          Type            = "oneshot";
          RemainAfterExit = true;
          ExecStart       = "${getExe pkgs.nftables} -f ${config.environment.etc."cloudcli/firewall.nft".source}";
          ExecReload      = "${getExe pkgs.nftables} -f ${config.environment.etc."cloudcli/firewall.nft".source}";
        };
      };
    } (perProject (p: {
      "cloudcli-netns-${p.name}" = {
        description = "Espace réseau du projet ${p.name}";
        wantedBy    = [ "multi-user.target" ];
        # Le pare-feu est en place avant l'ouverture du réseau du projet
        after       = [ "cloudcli-firewall.service" ];
        requires    = [ "cloudcli-firewall.service" ];
        path        = [ pkgs.iproute2 ];
        # Le recréer couperait le réseau des sessions en cours
        restartIfChanged = false;
        serviceConfig = { Type = "oneshot"; RemainAfterExit = true; };
        script = ''
          ip netns add ${netns p}
          ip link add ${veth p} type veth peer name eth0 netns ${netns p}
          ip addr add ${hostIp p}/30 dev ${veth p}
          ip link set ${veth p} up
          ip -n ${netns p} link set lo up
          ip -n ${netns p} addr add ${guestIp p}/30 dev eth0
          ip -n ${netns p} link set eth0 up
          ip -n ${netns p} route add default via ${hostIp p}
        '';
        preStop = ''
          ip link del ${veth p} || true
          ip netns del ${netns p} || true
        '';
      };

      # Gestionnaire systemd de l'utilisateur : Docker rootless vit dans l'espace réseau du projet
      "user@${toString (uidOf p)}" = {
        overrideStrategy = "asDropin";
        requires         = [ "cloudcli-netns-${p.name}.service" ];
        after            = [ "cloudcli-netns-${p.name}.service" ];
        restartIfChanged = false;
        serviceConfig    = isolation p;
      };

      "cloudcli-${p.name}" = {
        description = "CloudCLI du projet ${p.name}";
        wantedBy    = [ "multi-user.target" ];
        requires    = [ "cloudcli-netns-${p.name}.service" ];
        # Le dossier d'exécution (socket Docker) disparaît avec le gestionnaire de l'utilisateur
        bindsTo     = [ "user@${toString (uidOf p)}.service" ];
        after       = [ "cloudcli-netns-${p.name}.service" "user@${toString (uidOf p)}.service" ];
        # Un redémarrage interrompt les sessions en cours : à faire à la main après un déploiement
        restartIfChanged = false;
        path        = [ "/run/wrappers" config.virtualisation.docker.rootless.package config.nix.package pkgs.bubblewrap pkgs.socat ]
          ++ p.packages ++ [ "/run/current-system/sw" ];
        environment = {
          HOST            = "0.0.0.0";   # dans l'espace réseau du projet
          SERVER_PORT     = toString cfg.port;
          HOME            = homeDir p;
          WORKSPACES_ROOT = "${homeDir p}/projets";
          DOCKER_HOST     = dockerHost p;
          SHELL           = getExe pkgs.bashInteractive;
          # Sans réponse, une demande d'autorisation est refusée après ce délai (55 s à l'origine)
          CLAUDE_TOOL_APPROVAL_TIMEOUT_MS = toString (12 * 3600 * 1000);
        } // optionalAttrs (p.previews != {}) {
          CLOUDCLI_PREVIEWS = concatStringsSep " " (mapAttrsToList (domain: port: "https://${domain}=${toString port}") p.previews);
        };
        serviceConfig = isolation p // {
          User             = p.name;
          Group            = p.name;
          Slice            = "user-${toString (uidOf p)}.slice";
          WorkingDirectory = "${homeDir p}/projets";
          ExecStart        = "${getExe cfg.package} start";
          Restart          = "on-failure";
          RestartSec       = "5s";
          UMask            = "0077";

          # Pas de RestrictNamespaces ni de MemoryDenyWriteExecute : bubblewrap et Node en ont besoin
          NoNewPrivileges       = true;
          CapabilityBoundingSet = "";
          ProtectSystem         = "strict";
          ReadWritePaths        = [ (rootDir p) "/tmp" ];
          # /home, /root et /run/user masqués, sauf le dossier d'exécution du projet (socket Docker)
          ProtectHome           = "tmpfs";
          BindPaths             = (isolation p).BindPaths ++ [ "/run/user/${toString (uidOf p)}" ];
          BindReadOnlyPaths     = (isolation p).BindReadOnlyPaths ++ map (pluginMount p) (pluginsOf p);
          PrivateDevices        = true;
          ProtectClock          = true;
          ProtectKernelModules  = true;
          ProtectKernelLogs     = true;
          RestrictSUIDSGID      = true;
          RestrictRealtime      = true;
          LockPersonality       = true;
        };
      };
    })) ];
  };
}
