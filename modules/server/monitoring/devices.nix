# Équipements hors NixOS lus par le serveur de supervision à travers leur API : Proxmox VE
# (prometheus-pve-exporter) et routeurs RouterOS (mktxp). Les exporters tournent sur le serveur et
# n'écoutent qu'en local ; leurs secrets arrivent en credentials systemd et leur configuration est
# écrite au démarrage dans /run (rien de secret dans le store).
{ config, lib, pkgs, ... }:

let
  cfg  = config.shincraft.server.monitoring;
  pve  = cfg.proxmox;
  exp  = config.services.prometheus.exporters.pve;
  sops = config.shincraft.system.sops.enable;

  # Fichier fourni par le host, sinon secret sops du même nom
  secretPath = file: name: if file != null then file
    else if sops then config.sops.secrets.${name}.path
    else "/run/secrets/${name}";

  pveSecretName    = "pve/token";
  routerSecretName = name: "routeros/${name}-password";

  pveDir    = "/run/prometheus-pve-exporter";
  mktxpDir  = "/run/mktxp";
  mktxpAddr = "127.0.0.1:49090";
  jq        = "${pkgs.jq}/bin/jq";

  # Autorité donnée par le host, sinon magasin du système (chemin explicite : ni requests ni
  # le module ssl de Python ne le trouvent seuls de façon sûre sous NixOS)
  caPath = file: if file == null then "${config.security.pki.caBundle}" else "${file}";

  local = { instance = config.networking.hostName; host = config.networking.hostName; };

  # Configuration de l'exporter Proxmox (JSON, lu comme du YAML), avec le jeton
  pveConfig = pkgs.writeShellScript "prometheus-pve-exporter-config" ''
    set -euo pipefail
    ${jq} -n --rawfile token "$CREDENTIALS_DIRECTORY/token" \
      --arg user ${lib.escapeShellArg pve.user} --arg name ${lib.escapeShellArg pve.tokenName} \
      --argjson port ${toString pve.port} \
      --arg ca ${caPath pve.caFile} \
      '{ default: { user: $user, token_name: $name, token_value: ($token | rtrimstr("\n")),
                    port: $port, verify_ssl: $ca } }' > ${pveDir}/pve.yml
  '';

  # Proxmox interrogé par l'exporter local : l'adresse de l'API passe en paramètre `target`
  pveJob = {
    job_name        = "pve";
    metrics_path    = "/pve";
    params          = { module = [ "default" ]; cluster = [ "1" ]; node = [ "1" ]; };
    static_configs  = [ { targets = [ pve.address ]; labels = { instance = pve.name; host = pve.name; }; } ];
    relabel_configs = [
      { source_labels = [ "__address__" ]; target_label = "__param_target"; }
      { target_label = "__address__"; replacement = "127.0.0.1:${toString exp.port}"; }
    ];
  };

  # Configuration de mktxp, complétée par mktxp lui-même au démarrage (d'où une copie dans /run) :
  # API-SSL avec certificat vérifié, car mktxp envoie toujours le mot de passe en clair
  # (`plaintext_login`) ; identifiants dans un fichier à part. `enabled` vaut False par défaut.
  mktxpConf = pkgs.writeText "mktxp.conf" (lib.concatStrings (lib.mapAttrsToList (name: r: ''
    [${name}]
        enabled = True
        hostname = ${r.address}
        port = ${toString r.port}
        use_ssl = True
        no_ssl_certificate = False
        ssl_certificate_verify = True
        ssl_check_hostname = ${if r.checkHostname then "True" else "False"}
        ssl_ca_file = ${caPath r.caFile}
        credentials_file = ${mktxpDir}/${name}.yaml
        check_for_updates = False

  '') cfg.routers) + ''
    [default]
  '');
  # Écoute locale, ni sonde multi-cibles ni test de débit vers l'extérieur. `verbose_mode` est lu
  # après la réécriture des fichiers : absent, mktxp journalise une erreur à chaque démarrage.
  mktxpSystemConf = pkgs.writeText "_mktxp.conf" ''
    [MKTXP]
        listen = '${mktxpAddr}'
        enable_probe = False
        bandwidth = False
        verbose_mode = False
  '';
  mktxpConfig = pkgs.writeShellScript "mktxp-config" ''
    set -euo pipefail
    install -m 0600 ${mktxpConf} ${mktxpDir}/mktxp.conf
    install -m 0600 ${mktxpSystemConf} ${mktxpDir}/_mktxp.conf
    ${lib.concatStrings (lib.mapAttrsToList (name: r: ''
      ${jq} -n --arg user ${lib.escapeShellArg r.user} --rawfile password "$CREDENTIALS_DIRECTORY/${name}" \
        '{ username: $user, password: ($password | rtrimstr("\n")) }' > ${mktxpDir}/${name}.yaml
    '') cfg.routers)}
  '';

  routerModule = { name, ... }: with lib.types; {
    options = {
      address = lib.mkOption {
        type        = str;
        example     = "192.168.1.1";
        description = "Adresse de l'API du routeur, telle que dans son certificat";
      };
      port = lib.mkOption {
        type        = ints.u16;
        default     = 8729;
        description = "Port du service `api-ssl`";
      };
      user = lib.mkOption {
        type        = str;
        default     = "mktxp";
        description = "Utilisateur RouterOS (groupe aux droits `read` et `api` seulement)";
      };
      passwordFile = lib.mkOption {
        type        = nullOr str;
        default     = null;
        description = "Mot de passe de l'utilisateur (défaut : secret sops `routeros/${name}-password`)";
      };
      caFile = lib.mkOption {
        type        = nullOr path;
        default     = null;
        example     = lib.literalExpression "./routeur-ca.crt";
        description = "Certificat de l'autorité qui a signé celui de `api-ssl` (null : autorités du système)";
      };
      checkHostname = lib.mkOption {
        type        = bool;
        default     = true;
        description = "Vérifier que le certificat du routeur porte `address` (nom ou adresse IP)";
      };
    };
  };
in
with lib;
with types;
{
  options.shincraft.server.monitoring = {
    proxmox = {
      enable = mkEnableOption "collecte de l'API Proxmox VE (prometheus-pve-exporter, jeton en lecture seule)";
      name = mkOption {
        type        = str;
        default     = "proxmox";
        description = "Nom de l'hôte dans les métriques (labels `instance` et `host`), le même que dans `targets`";
      };
      address = mkOption {
        type        = str;
        example     = "192.168.1.5";
        description = "Adresse de l'API, telle que dans son certificat";
      };
      port = mkOption {
        type        = ints.u16;
        default     = 8006;
        description = "Port de l'API";
      };
      user = mkOption {
        type        = str;
        default     = "monitoring@pve";
        description = "Utilisateur Proxmox propriétaire du jeton (rôle `PVEAuditor`)";
      };
      tokenName = mkOption {
        type        = str;
        default     = "monitoring";
        description = "Nom du jeton d'API de `user`";
      };
      tokenFile = mkOption {
        type        = nullOr str;
        default     = null;
        description = "Valeur du jeton (défaut : secret sops `${pveSecretName}`)";
      };
      caFile = mkOption {
        type        = nullOr path;
        default     = null;
        example     = literalExpression "./pve-root-ca.pem";
        description = ''
          Certificat de l'autorité qui a signé celui de l'API (`/etc/pve/pve-root-ca.pem` pour le
          certificat d'origine). null : autorités du système (certificat ACME).
        '';
      };
    };

    routers = mkOption {
      type        = attrsOf (submodule routerModule);
      default     = {};
      example     = literalExpression ''{ routeur = { address = "192.168.1.1"; caFile = ./routeur-ca.crt; }; }'';
      description = ''
        Routeurs RouterOS lus par mktxp en API-SSL, par nom (label `routerboard_name`). Le nom sert
        aussi au secret sops du mot de passe et au nom affiché de leurs journaux syslog.
      '';
    };
  };

  config = mkIf cfg.enable (mkMerge [
    (mkIf pve.enable {
      services.prometheus.exporters.pve = {
        enable        = true;
        listenAddress = "127.0.0.1";
      };
      systemd.services.prometheus-pve-exporter.serviceConfig = {
        LoadCredential   = mkForce [ "token:${secretPath pve.tokenFile pveSecretName}" ];
        RuntimeDirectory = "prometheus-pve-exporter";
        ExecStartPre     = pveConfig;
        ExecStart        = mkForce
          "${exp.package}/bin/pve_exporter --config.file ${pveDir}/pve.yml --web.listen-address 127.0.0.1:${toString exp.port}";
      };
      services.victoriametrics.prometheusConfig.scrape_configs = [ pveJob ];
      sops.secrets = mkIf (sops && pve.tokenFile == null) {
        ${pveSecretName}.restartUnits = [ "prometheus-pve-exporter.service" ];
      };
    })

    (mkIf (cfg.routers != {}) {
      systemd.services.mktxp = {
        description = "Exporter Prometheus des routeurs RouterOS (mktxp)";
        wantedBy    = [ "multi-user.target" ];
        wants       = [ "network-online.target" ];
        after       = [ "network-online.target" ];
        environment.HOME = mktxpDir;
        serviceConfig = {
          ExecStartPre     = mktxpConfig;
          ExecStart        = "${pkgs.mktxp}/bin/mktxp --cfg-dir ${mktxpDir} export";
          LoadCredential   = mapAttrsToList (name: r: "${name}:${secretPath r.passwordFile (routerSecretName name)}") cfg.routers;
          Restart          = "always";
          RestartSec       = "30s";
          DynamicUser      = true;
          RuntimeDirectory = "mktxp";
          UMask            = "0077";
          # Même durcissement que les exporters de nixpkgs
          CapabilityBoundingSet   = [ "" ];
          DeviceAllow             = [ "" ];
          LockPersonality         = true;
          MemoryDenyWriteExecute  = true;
          NoNewPrivileges         = true;
          PrivateDevices          = true;
          PrivateTmp              = true;
          ProtectClock            = true;
          ProtectControlGroups    = true;
          ProtectHome             = true;
          ProtectHostname         = true;
          ProtectKernelLogs       = true;
          ProtectKernelModules    = true;
          ProtectKernelTunables   = true;
          ProtectSystem           = "strict";
          RemoveIPC               = true;
          RestrictAddressFamilies = [ "AF_INET" "AF_INET6" ];
          RestrictNamespaces      = true;
          RestrictRealtime        = true;
          RestrictSUIDSGID        = true;
          SystemCallArchitectures = "native";
          SystemCallFilter        = [ "@system-service" "~@privileged" ];
        };
      };
      services.victoriametrics.prometheusConfig.scrape_configs = [
        { job_name = "mktxp"; static_configs = [ { targets = [ mktxpAddr ]; labels = local; } ]; }
      ];
      sops.secrets = mkIf sops (mapAttrs' (name: _: nameValuePair (routerSecretName name) {
        restartUnits = [ "mktxp.service" ];
      }) (filterAttrs (_: r: r.passwordFile == null) cfg.routers));

      assertions = [{
        assertion = all (name: builtins.match "[A-Za-z0-9_-]+" name != null) (attrNames cfg.routers);
        message   = "shincraft.server.monitoring.routers : noms limités à lettres, chiffres, `_` et `-` (section de mktxp.conf, fichier, secret).";
      }];
    })
  ]);
}
