{ config, lib, pkgs, ... }:

let
  cfg    = config.shincraft.server.monitoring;
  oidc   = cfg.grafana.oidc;
  sops   = config.shincraft.system.sops.enable;
  backup = config.shincraft.system.backup.enable;

  # Fichier fourni par le host, sinon secret sops du même nom
  secretPath = file: name: if file != null then file
    else if sops then config.sops.secrets.${name}.path
    else "/run/secrets/${name}";

  adminSecretName = "grafana/admin-password";
  keySecretName   = "grafana/secret-key";
  oidcSecretName  = "oidc/${oidc.clientId}";

  # Bases et Grafana n'écoutent qu'en local : nginx expose Grafana (vhost) et la seule adresse
  # d'envoi du journal ; le syslog UDP arrive directement sur VictoriaLogs
  vmAddr      = "127.0.0.1:8428";
  vlAddr      = "127.0.0.1:9428";
  grafanaPort = 3000;

  stateDir  = "/var/lib/shincraft-monitoring";
  # Clé des API d'administration (snapshots, suppression de séries, partitions de logs), générée sur
  # la machine : sans elle, un compte Grafana pourrait les appeler via le proxy des sources de données
  adminKey  = "${stateDir}/admin.key";
  keyFlag   = service: "file:///run/credentials/${service}.service/admin-key";
  stageDir  = "${stateDir}/backup";   # copie cohérente des bases, sauvegardée par restic
  vlData    = "/var/lib/private/${config.services.victorialogs.stateDir}";
  vmData    = "/var/lib/private/${config.services.victoriametrics.stateDir}";
  grafanaDb = config.services.grafana.settings.database.path;

  iptables = addr: if lib.hasInfix ":" addr then "ip6tables" else "iptables";
  fmtAddr  = addr: if lib.hasInfix ":" addr then "[${addr}]" else addr;

  # Machines collectées et sources supplémentaires : seules autorisées à envoyer leur journal
  logSources = lib.unique (lib.mapAttrsToList (_: t: t.address) cfg.targets ++ cfg.logs.allowFrom);

  local = { instance = config.networking.hostName; host = config.networking.hostName; };
  localJob = name: addr: { job_name = name; static_configs = [ { targets = [ addr ]; labels = local; } ]; };

  # Un job par exporter (node, fail2ban…), une cible par machine, nommée par son label `instance`
  exporterNames = lib.unique (lib.concatMap (t: lib.attrNames t.exporters) (lib.attrValues cfg.targets));
  exporterJobs  = map (name: {
    job_name       = name;
    static_configs = lib.mapAttrsToList (host: t: {
      targets = [ "${fmtAddr t.address}:${toString t.exporters.${name}}" ];
      labels  = { instance = host; inherit host; };
    }) (lib.filterAttrs (_: t: t.exporters ? ${name}) cfg.targets);
  }) exporterNames;

  # Nom de machine par adresse IP (sources de journaux), pour la vue d'ensemble et les alertes
  hostNames  = import ./names.nix { inherit lib cfg; inherit (config.networking) hosts; };
  dashboards = import ./dashboards.nix { inherit lib pkgs cfg exporterNames hostNames; };

  # Sauvegarde : snapshots cohérents des deux bases et copie de la base Grafana, rassemblés à un
  # chemin fixe en liens physiques (aucune place en plus ; restic ne relit que les nouveaux fichiers
  # grâce à --ignore-ctime). Dossier de travail et bases sur le même système de fichiers (/var/lib),
  # sinon copie complète à chaque passage.
  backupPrepare = pkgs.writeShellScript "monitoring-backup-prepare" ''
    set -euo pipefail
    export PATH=${lib.makeBinPath (with pkgs; [ coreutils curl jq sqlite ])}
    key=$(< ${adminKey})
    stage=${stageDir}.new
    rm -rf "$stage"
    mkdir -p "$stage/victorialogs/partitions" "$stage/grafana"

    copy() {  # copy <source> <destination> [options de cp en plus]
      local src=$1 dst=$2
      shift 2
      cp -al "$@" "$src" "$dst" 2>/dev/null || { rm -rf "$dst"; cp -a --reflink=auto "$@" "$src" "$dst"; }
    }

    # Listes lues dans des variables : une base injoignable arrête la sauvegarde (set -e), au lieu
    # d'une boucle vide qui enregistrerait une sauvegarde sans ses données

    # VictoriaLogs : un snapshot par partition (jour) ; ceux d'une sauvegarde interrompue d'abord supprimés
    vl=http://${vlAddr}/internal/partition/snapshot
    stale=$(curl -sf -X POST "$vl/list?authKey=$key" | jq -r '.[]')
    for p in $stale; do
      curl -sf -X POST "$vl/delete?authKey=$key&path=$p" >/dev/null
    done
    created=$(curl -sf -X POST "$vl/create?authKey=$key" | jq -r '.[]')
    for p in $created; do
      copy "$p" "$stage/victorialogs/partitions/$(basename "$(dirname "$(dirname "$p")")")"
      curl -sf -X POST "$vl/delete?authKey=$key&path=$p" >/dev/null
    done

    # VictoriaMetrics : snapshot fait de liens symboliques, suivis à la copie (-L)
    vm=http://${vmAddr}/snapshot
    stale=$(curl -sf "$vm/list?authKey=$key" | jq -r '.snapshots[]')
    for n in $stale; do
      curl -sf -X POST "$vm/delete?authKey=$key&snapshot=$n" >/dev/null
    done
    n=$(curl -sf -X POST "$vm/create?authKey=$key" | jq -er .snapshot)
    copy "/var/lib/${config.services.victoriametrics.stateDir}/snapshots/$n" "$stage/victoriametrics" -L
    curl -sf -X POST "$vm/delete?authKey=$key&snapshot=$n" >/dev/null

    if [ -e ${grafanaDb} ]; then
      sqlite3 ${grafanaDb} ".backup '$stage/grafana/grafana.db'"
    fi

    rm -rf ${stageDir}
    mv "$stage" ${stageDir}
  '';

  # Restauration au démarrage des bases vides (VM réinstallée), avant le lancement des services
  restore = let b = config.services.restic.backups.monitoring; in pkgs.writeShellScript "monitoring-restore" ''
    set -euo pipefail
    export PATH=${lib.makeBinPath (with pkgs; [ coreutils b.package ])}

    needVl=0; needVm=0; needDb=0
    [ -n "$(ls -A ${vlData}/partitions 2>/dev/null)" ] || needVl=1
    [ -e ${vmData}/data ] || needVm=1
    [ -e ${grafanaDb} ] || needDb=1
    if [ "$needVl$needVm$needDb" = 000 ]; then exit 0; fi

    export RESTIC_REPOSITORY=${lib.escapeShellArg b.repository}
    export RESTIC_PASSWORD_FILE=${lib.escapeShellArg b.passwordFile}
    set -a; . ${b.environmentFile}; set +a

    # Lectures sans verrou : rien n'est écrit dans le dépôt (bucket éventuellement en Object Lock)
    set +e
    snapshots=$(restic --no-cache --no-lock snapshots --latest 1 --json)
    rc=$?
    set -e
    case $rc in
      0)  ;;
      10) echo "Pas encore de dépôt de sauvegarde : démarrage à vide"; exit 0 ;;
      *)  echo "Dépôt de sauvegarde inaccessible (code $rc) : démarrage bloqué pour ne pas repartir à vide" >&2
          exit 1 ;;
    esac
    if [ "$snapshots" = "[]" ] || [ "$snapshots" = "null" ]; then
      echo "Dépôt sans sauvegarde : démarrage à vide"; exit 0
    fi

    tmp=${stateDir}/restore
    rm -rf "$tmp"
    restic --no-cache --no-lock restore latest --target "$tmp"
    src="$tmp${stageDir}"
    install -d -m 0700 /var/lib/private

    # Dossiers des services à DynamicUser : systemd les rend au bon utilisateur au démarrage
    if [ $needVl = 1 ] && [ -d "$src/victorialogs/partitions" ]; then
      echo "Restauration de VictoriaLogs"
      install -d -m 0700 ${vlData}
      rm -rf ${vlData}/partitions
      mv "$src/victorialogs/partitions" ${vlData}/partitions
    fi
    if [ $needVm = 1 ] && [ -d "$src/victoriametrics/data" ]; then
      echo "Restauration de VictoriaMetrics"
      install -d -m 0700 ${vmData}
      for d in data metadata; do
        rm -rf "${vmData}/$d"
        if [ -e "$src/victoriametrics/$d" ]; then mv "$src/victoriametrics/$d" "${vmData}/$d"; fi
      done
    fi
    if [ $needDb = 1 ] && [ -e "$src/grafana/grafana.db" ]; then
      echo "Restauration de la base Grafana"
      install -d -o grafana -g grafana -m 0750 "$(dirname ${grafanaDb})"
      install -o grafana -g grafana -m 0640 "$src/grafana/grafana.db" ${grafanaDb}
    fi
    rm -rf "$tmp"
  '';

  stores = [ "victoriametrics.service" "victorialogs.service" "grafana.service" ];

  targetModule = with lib.types; {
    options = {
      address = lib.mkOption {
        type        = str;
        example     = "192.168.1.30";
        description = "Adresse IP de la machine";
      };
      exporters = lib.mkOption {
        type        = attrsOf ints.u16;
        default     = {};
        example     = { node = 9100; fail2ban = 9191; };
        description = "Ports des exporters, par nom (un job de collecte par nom)";
      };
    };
  };
in
with lib;
with types;
{
  # Proxmox VE et routeurs RouterOS (exporters locaux)
  imports = [ ./devices.nix ./alerting.nix ];

  options.shincraft.server.monitoring = {
    enable = mkEnableOption "Serveur de supervision : VictoriaMetrics (métriques), VictoriaLogs (journaux) et Grafana";

    hostName = mkOption {
      type        = str;
      example     = "monitoring.mondomaine.fr";
      description = "Nom de domaine de Grafana (vhost nginx local servi en HTTP, HTTPS terminé par le reverse proxy)";
    };

    openFirewall = mkOption {
      type        = bool;
      default     = false;
      description = "Ouvrir le port 80 (accès à Grafana depuis le reverse proxy, voir `shincraft.server.reverseProxies`)";
    };

    retention = mkOption {
      type        = str;
      default     = "1y";
      example     = "90d";
      description = "Durée de conservation des métriques et des journaux (suffixes d, w, y)";
    };

    scrapeInterval = mkOption {
      type        = str;
      default     = "30s";
      description = "Intervalle de collecte des exporters";
    };

    targets = mkOption {
      type        = attrsOf (submodule targetModule);
      default     = {};
      example     = literalExpression ''
        {
          web = { address = "192.168.1.30"; exporters = { node = 9100; fail2ban = 9191; }; };
        }
      '';
      description = ''
        Machines à collecter, par nom (labels `instance` et `host`). Pour une machine NixOS avec
        `shincraft.system.monitoring`, reprendre son `target` depuis `nixosConfigurations` (voir
        docs/monitoring.md). Leurs adresses sont aussi autorisées à envoyer leur journal.
      '';
    };

    logs = {
      port = mkOption {
        type        = ints.u16;
        default     = 9429;
        description = ''
          Port de réception du journal systemd (`systemd-journal-upload`). nginx n'y expose que l'adresse
          d'envoi, impose l'IP de l'expéditeur (champ `remote_ip`) et ignore ses en-têtes d'ingestion.
        '';
      };
      allowFrom = mkOption {
        type        = listOf str;
        default     = [];
        example     = [ "192.168.1.5" ];
        description = "Autres adresses autorisées à envoyer leur journal (ex. hôte Proxmox), en plus de celles de `targets`";
      };
      maxDiskUsagePercent = mkOption {
        type        = nullOr (ints.between 1 100);
        default     = 90;
        description = ''
          Taux d'occupation du disque au-delà duquel VictoriaLogs supprime les jours les plus anciens,
          avant la fin de `retention`. `null` : jamais, au risque de remplir le disque.
        '';
      };
      syslog = {
        port = mkOption {
          type        = ints.u16;
          default     = 5514;
          description = "Port UDP de réception syslog (RFC 3164 ou 5424, horodaté à la réception)";
        };
        allowFrom = mkOption {
          type        = listOf str;
          default     = [];
          example     = [ "192.168.1.1" ];
          description = "Adresses autorisées à envoyer du syslog (ex. routeur RouterOS). Liste vide : pas de réception syslog.";
        };
      };
    };

    grafana = {
      adminPasswordFile = mkOption {
        type        = nullOr str;
        default     = null;
        description = "Mot de passe du compte local `admin` (défaut : secret sops `${adminSecretName}`)";
      };
      secretKeyFile = mkOption {
        type        = nullOr str;
        default     = null;
        description = "Clé de chiffrement des secrets de la base Grafana (défaut : secret sops `${keySecretName}`)";
      };
      oidc = {
        enable = mkEnableOption "connexion SSO avec Kanidm (OAuth2 avec PKCE)";
        kanidmUrl = mkOption {
          type        = str;
          example     = "https://idm.mondomaine.fr";
          description = "Adresse de Kanidm (client OAuth2 déclaré avec `shincraft.server.kanidm.oauth2.<clientId>`)";
        };
        clientId = mkOption {
          type        = str;
          default     = "grafana";
          description = "Identifiant du client OAuth2 dans Kanidm";
        };
        clientSecretFile = mkOption {
          type        = nullOr str;
          default     = null;
          description = "Secret du client OAuth2 (défaut : secret sops `oidc/<clientId>`, même valeur que côté Kanidm)";
        };
        role = mkOption {
          type        = enum [ "Viewer" "Editor" "Admin" ];
          default     = "Admin";
          description = "Rôle Grafana de tout utilisateur autorisé par Kanidm (membre du groupe du client OAuth2)";
        };
        ssoOnly = mkOption {
          type        = bool;
          default     = false;
          description = ''
            Masquer le formulaire de mot de passe et rediriger vers Kanidm. Le compte `admin` local ne sert
            plus qu'à l'API : sans lui, Grafana est inaccessible quand Kanidm l'est.
          '';
        };
      };
    };

    restoreOnEmpty = mkOption {
      type        = bool;
      default     = true;
      description = ''
        Avec `shincraft.system.backup` : au démarrage, restaurer la dernière sauvegarde dans les bases
        vides (VM réinstallée) avant de lancer les services. Dépôt de sauvegarde injoignable : les
        services ne démarrent pas, plutôt que de repartir à vide puis d'écraser la sauvegarde.
      '';
    };
  };

  config = mkIf cfg.enable (mkMerge [
    {
      services.victoriametrics = {
        enable          = true;
        listenAddress   = vmAddr;
        retentionPeriod = cfg.retention;
        prometheusConfig = {
          global.scrape_interval = cfg.scrapeInterval;
          scrape_configs = [
            (localJob "victoriametrics" vmAddr)
            (localJob "victorialogs" vlAddr)
            (localJob "grafana" "127.0.0.1:${toString grafanaPort}")
          ] ++ exporterJobs;
        };
        extraOptions = map (flag: "-${flag}=${keyFlag "victoriametrics"}") [
          "snapshotAuthKey" "deleteAuthKey" "forceMergeAuthKey" "reloadAuthKey" "search.resetCacheAuthKey"
        ];
      };

      services.victorialogs = {
        enable        = true;
        listenAddress = vlAddr;
        extraOptions  = [
          "-retentionPeriod=${cfg.retention}"
          # Champs `__CURSOR`… du journal : position d'origine de chaque entrée, pour renvoyer un trou
          "-journald.includeEntryMetadata"
        ] ++ map (flag: "-${flag}=${keyFlag "victorialogs"}") [
          "partitionManageAuthKey" "forceMergeAuthKey" "forceFlushAuthKey" "deleteAuthKey" "logNewStreamsAuthKey"
        ] ++ optional (cfg.logs.maxDiskUsagePercent != null)
          "-retention.maxDiskUsagePercent=${toString cfg.logs.maxDiskUsagePercent}"
        # Horodatage à la réception : le format BSD (RouterOS) n'a ni année ni fuseau horaire
        ++ optionals (cfg.logs.syslog.allowFrom != []) [
          "-syslog.listenAddr.udp=:${toString cfg.logs.syslog.port}"
          "-syslog.useRemoteIP.udp=true"
          "-syslog.useLocalTimestamp.udp=true"
        ];
      };

      systemd.tmpfiles.rules = [ "d ${stateDir} 0700 root root -" ];

      systemd.services.monitoring-admin-key = {
        description = "Clé des API d'administration de VictoriaMetrics et VictoriaLogs";
        requiredBy  = [ "victoriametrics.service" "victorialogs.service" ];
        before      = [ "victoriametrics.service" "victorialogs.service" ];
        serviceConfig = {
          Type            = "oneshot";
          RemainAfterExit = true;
          UMask           = "0077";
        };
        script = ''
          if [ ! -s ${adminKey} ]; then
            mkdir -p ${stateDir}
            od -An -tx1 -N32 /dev/urandom | tr -d ' \n' > ${adminKey}.tmp
            mv ${adminKey}.tmp ${adminKey}
          fi
        '';
      };
      systemd.services.victoriametrics.serviceConfig.LoadCredential = [ "admin-key:${adminKey}" ];
      systemd.services.victorialogs.serviceConfig.LoadCredential    = [ "admin-key:${adminKey}" ];

      services.grafana = {
        enable             = true;
        # Avec des plugins déclarés, Grafana n'a plus les sources de données livrées à part
        # (prometheus, loki…) : les ajouter ici
        declarativePlugins = with pkgs.grafanaPlugins; [ prometheus victoriametrics-logs-datasource ];
        settings = {
          server = {
            http_addr = "127.0.0.1";
            http_port = grafanaPort;
            domain    = cfg.hostName;
            root_url  = "https://${cfg.hostName}/";
          };
          security = {
            admin_user       = "admin";
            admin_password   = "$__file{/run/credentials/grafana.service/admin-password}";
            secret_key       = "$__file{/run/credentials/grafana.service/secret-key}";
            cookie_secure    = true;
            disable_gravatar = true;
          };
          users.allow_sign_up = false;
          auth.disable_login_form = oidc.enable && oidc.ssoOnly;
          dashboards.default_home_dashboard_path = "${dashboards}/vue-d-ensemble.json";
          # Rien n'est envoyé à l'extérieur : ni statistiques, ni recherche de mises à jour, ni
          # snapshots publiés sur snapshots.raintank.io
          analytics = {
            reporting_enabled        = false;
            check_for_updates        = false;
            check_for_plugin_updates = false;
            feedback_links_enabled   = false;
          };
          snapshots.external_enabled = false;
          news.news_feed_enabled     = false;

          "auth.generic_oauth" = mkIf oidc.enable {
            enabled               = true;
            name                  = "Kanidm";
            client_id             = oidc.clientId;
            client_secret         = "$__file{/run/credentials/grafana.service/oidc-secret}";
            scopes                = "openid profile email";
            auth_url              = "${oidc.kanidmUrl}/ui/oauth2";
            token_url             = "${oidc.kanidmUrl}/oauth2/token";
            api_url               = "${oidc.kanidmUrl}/oauth2/openid/${oidc.clientId}/userinfo";
            use_pkce              = true;
            use_refresh_token     = true;
            allow_sign_up         = true;
            auto_login            = oidc.ssoOnly;
            login_attribute_path  = "preferred_username";
            email_attribute_path  = "email";
            name_attribute_path   = "name";
            # Chaîne fixe en JMESPath ('Admin'), entourée de guillemets doubles : le lecteur INI de
            # Grafana retire les guillemets qui entourent une valeur, et `Admin` seul serait un champ
            role_attribute_path   = "\"'${oidc.role}'\"";
            role_attribute_strict = true;
          };
        };

        provision = {
          enable = true;
          datasources.settings = {
            apiVersion  = 1;
            datasources = [
              {
                name      = "VictoriaMetrics";
                uid       = "victoriametrics";
                type      = "prometheus";
                access    = "proxy";
                url       = "http://${vmAddr}";
                isDefault = true;
                editable  = false;
                jsonData  = { timeInterval = cfg.scrapeInterval; };
              }
              {
                name     = "VictoriaLogs";
                uid      = "victorialogs";
                type     = "victoriametrics-logs-datasource";
                access   = "proxy";
                url      = "http://${vlAddr}";
                editable = false;
              }
            ];
          };
          dashboards.settings.providers = [{
            name            = "shincraft";
            folder          = "Supervision";
            disableDeletion = true;
            options.path    = dashboards;
          }];
        };
      };

      # Secrets lus par systemd (root) et passés en credentials : aucun fichier au nom de grafana,
      # et le secret OIDC peut appartenir à Kanidm s'il tourne sur la même machine
      systemd.services.grafana.serviceConfig.LoadCredential = [
        "admin-password:${secretPath cfg.grafana.adminPasswordFile adminSecretName}"
        "secret-key:${secretPath cfg.grafana.secretKeyFile keySecretName}"
      ] ++ optional oidc.enable "oidc-secret:${secretPath oidc.clientSecretFile oidcSecretName}";

      sops.secrets = mkIf sops (mkMerge [
        (mkIf (cfg.grafana.adminPasswordFile == null) { ${adminSecretName} = { restartUnits = [ "grafana.service" ]; }; })
        (mkIf (cfg.grafana.secretKeyFile == null)     { ${keySecretName}   = { restartUnits = [ "grafana.service" ]; }; })
        (mkIf (oidc.enable && oidc.clientSecretFile == null) { ${oidcSecretName} = { restartUnits = [ "grafana.service" ]; }; })
      ]);

      services.nginx = {
        enable = true;
        virtualHosts = {
          ${cfg.hostName}.locations = {
            "/" = {
              proxyPass                = "http://127.0.0.1:${toString grafanaPort}";
              proxyWebsockets          = true;
              recommendedProxySettings = true;
            };
            # Métriques de Grafana : lues en local par VictoriaMetrics, pas publiées via le proxy
            "= /metrics".return = "404";
          };

          # Réception du journal : seule l'adresse d'envoi est exposée (ni lecture, ni administration)
          monitoring-logs = {
            listen = [ { addr = "0.0.0.0"; port = cfg.logs.port; } ]
              ++ optional config.networking.enableIPv6 { addr = "[::]"; port = cfg.logs.port; };
            extraConfig = ''
              access_log off;
              ${concatMapStrings (addr: "allow ${addr};\n") logSources}deny all;
            '';
            locations."= /insert/journald/upload".extraConfig = ''
              # Envoi en flux continu : ni taille maximale ni mise en tampon de la requête
              client_max_body_size 0;
              client_body_timeout 10m;
              proxy_request_buffering off;
              proxy_http_version 1.1;
              proxy_read_timeout 10m;
              # En-têtes et paramètres de la source ignorés (champs, flux, tenant) ; IP réelle imposée
              proxy_pass_request_headers off;
              proxy_set_header Host $host;
              proxy_set_header Content-Type $content_type;
              proxy_set_header Content-Encoding $http_content_encoding;
              proxy_set_header VL-Extra-Fields "remote_ip=$remote_addr";
              rewrite ^ /insert/journald/upload? break;
              proxy_pass http://${vlAddr};
            '';
            locations."/".return = "404";
          };
        };
      };

      networking.firewall = {
        allowedTCPPorts = mkIf cfg.openFirewall [ 80 ];
        extraCommands =
          concatMapStrings (addr:
            "${iptables addr} -A nixos-fw -p tcp --dport ${toString cfg.logs.port} -s ${addr} -j nixos-fw-accept\n"
          ) logSources
          + concatMapStrings (addr:
            "${iptables addr} -A nixos-fw -p udp --dport ${toString cfg.logs.syslog.port} -s ${addr} -j nixos-fw-accept\n"
          ) cfg.logs.syslog.allowFrom;
      };

      assertions = [
        {
          assertion = !config.networking.nftables.enable;
          message   = "shincraft.server.monitoring : seul le pare-feu iptables est géré (networking.nftables.enable = false).";
        }
        {
          assertion = (cfg.grafana.adminPasswordFile == null || cfg.grafana.secretKeyFile == null
                       || (oidc.enable && oidc.clientSecretFile == null)) -> sops;
          message   = "shincraft.server.monitoring.grafana : fournir les fichiers de secrets ou activer shincraft.system.sops.";
        }
      ];
    }

    # Sauvegarde horaire (si shincraft.system.backup est activé) et restauration des bases vides
    {
      shincraft.system.backup.jobs.monitoring = {
        paths          = [ stageDir ];
        prepareCommand = "${backupPrepare}";
        startAt        = mkDefault "hourly";
        pruneOpts      = mkDefault [ "--keep-hourly 48" "--keep-daily 30" "--keep-weekly 8" ];
      };
    }

    (mkIf backup {
      services.restic.backups.monitoring = {
        extraBackupArgs      = [ "--ignore-ctime" ];
        # Les liens physiques retiennent des fichiers que les bases ont pu supprimer depuis
        backupCleanupCommand = "rm -rf ${stageDir} ${stageDir}.new";
      };
      systemd.services.restic-backups-monitoring = {
        after = [ "monitoring-restore.service" ] ++ stores;
        wants = stores;
      };
    })

    (mkIf (backup && cfg.restoreOnEmpty) {
      systemd.services.monitoring-restore = {
        description = "Restauration des bases de supervision vides depuis la dernière sauvegarde";
        requiredBy  = stores;
        before      = stores;
        wants       = [ "network-online.target" ];
        after       = [ "network-online.target" ];
        serviceConfig = {
          Type            = "oneshot";
          RemainAfterExit = true;
          TimeoutStartSec = "infinity";
          ExecStart       = restore;
        };
      };
    })
  ]);
}
