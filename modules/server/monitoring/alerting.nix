# Alertes du serveur de supervision : vmalert évalue les règles (une instance pour les métriques,
# une pour les journaux) et Alertmanager regroupe et envoie. Critiques : ntfy à toute heure, SMS
# Free Mobile si ntfy échoue (relais local). Avertissements : ntfy et e-mail, en journée seulement.
# Un battement de cœur vers un service externe signale une supervision tombée.
{ config, lib, pkgs, ... }:

let
  cfg      = config.shincraft.server.monitoring;
  alerting = cfg.alerting;
  sops     = config.shincraft.system.sops.enable;

  # Fichier fourni par le host, sinon secret sops du même nom
  secretPath = file: name: if file != null then file
    else if sops then config.sops.secrets.${name}.path
    else "/run/secrets/${name}";

  ntfySecretName      = "ntfy/monitoring-token";
  freeSecretName      = "alerting/free-mobile-key";
  smtpSecretName      = "alerting/smtp-password";
  heartbeatSecretName = "alerting/heartbeat-url";

  vmUrl     = "http://127.0.0.1:8428";
  vlUrl     = "http://127.0.0.1:9428";
  amAddr    = "127.0.0.1:9093";
  relayAddr = "127.0.0.1:9095";
  vmalertAddr = { metrics = "127.0.0.1:8880"; logs = "127.0.0.1:8881"; };
  amCred    = name: "/run/credentials/alertmanager.service/${name}";

  hostNames = import ./names.nix { inherit lib cfg; inherit (config.networking) hosts; };
  rules     = import ./rules.nix { inherit lib cfg hostNames; };

  # Règles vérifiées à la construction (syntaxe MetricsQL / LogsQL, modèles)
  checkedRules = name: type: groups: pkgs.runCommand "vmalert-${name}-rules.yml" {
    nativeBuildInputs = [ config.services.vmalert.package ];
    rules = (pkgs.formats.yaml { }).generate "rules.yml" { inherit groups; };
  } ''
    vmalert -dryRun -rule.defaultRuleType=${type} -rule="$rules" -loggerLevel=ERROR
    cp "$rules" $out
  '';

  instance = name: type: datasource: groups: {
    enable   = true;
    settings = {
      "datasource.url"       = datasource;
      "notifier.url"         = [ "http://${amAddr}" ];
      # État des alertes conservé dans VictoriaMetrics : une alerte en cours le reste au redémarrage
      "remoteWrite.url"      = vmUrl;
      "remoteRead.url"       = vmUrl;
      "httpListenAddr"       = vmalertAddr.${name};
      "rule.defaultRuleType" = type;
      "external.url"         = "https://${cfg.hostName}";
    };
    rules = { inherit groups; };
  };

  # Avertissements la journée seulement : la nuit, ils attendent le matin (et disparaissent s'ils
  # sont résolus entre-temps)
  quiet = alerting.quietHours;

  # Alertes en cours et silences, dans Grafana : la source y est désignée par son nom, pas son uid
  amSource  = "Alertmanager";
  alertsUrl = "https://${cfg.hostName}/alerting/groups?alertmanager=${amSource}";

  # E-mail en texte, rédigé comme les notifications ntfy (le modèle par défaut, en HTML, renvoie
  # vers l'adresse locale d'Alertmanager, injoignable)
  email = {
    to              = alerting.email.to;
    send_resolved   = true;
    headers.Subject = lib.concatStrings [
      "{{ if .Alerts.Firing }}{{ if eq (len .Alerts.Firing) 1 }}Avertissement : "
      "{{ (index .Alerts.Firing 0).Annotations.summary }}{{ else }}{{ len .Alerts.Firing }} avertissements{{ end }}"
      "{{ else }}{{ if eq (len .Alerts.Resolved) 1 }}Résolu : {{ (index .Alerts.Resolved 0).Annotations.summary }}"
      "{{ else }}{{ len .Alerts.Resolved }} alertes résolues{{ end }}{{ end }}"
    ];
    html = "";
    text = ''
      {{ range .Alerts.Firing }}- {{ .Annotations.summary }}
      {{ end }}{{ if .Alerts.Resolved }}{{ if .Alerts.Firing }}
      Résolu :
      {{ end }}{{ range .Alerts.Resolved }}- {{ .Annotations.summary }}
      {{ end }}{{ end }}
      Alertes en cours et silences : ${alertsUrl}
    '';
  };

  receivers = [
    { name = "critique"; webhook_configs = [ { url = "http://${relayAddr}/critique"; send_resolved = true; } ]; }
    {
      name            = "avertissement";
      webhook_configs = [ { url = "http://${relayAddr}/avertissement"; send_resolved = true; } ];
      email_configs   = lib.optional alerting.email.enable email;
    }
    ({ name = "battement"; } // lib.optionalAttrs alerting.heartbeat.enable {
      webhook_configs = [ { url_file = amCred "heartbeat-url"; send_resolved = false; } ];
    })
  ];

  alertmanagerConfig = {
    global = lib.optionalAttrs alerting.email.enable {
      smtp_smarthost          = alerting.email.smarthost;
      smtp_from               = alerting.email.from;
      smtp_auth_username      = alerting.email.username;
      smtp_auth_password_file = amCred "smtp-password";
      smtp_require_tls        = true;
    };
    route = {
      receiver        = "avertissement";
      group_by        = [ "alertname" ];
      group_wait      = "30s";
      group_interval  = "5m";
      repeat_interval = "12h";
      routes = [
        {
          matchers        = [ ''alertname="Watchdog"'' ];
          receiver        = "battement";
          group_wait      = "0s";
          group_interval  = "1m";
          repeat_interval = alerting.heartbeat.interval;
        }
        { matchers = [ ''severity="critical"'' ]; receiver = "critique"; repeat_interval = "4h"; }
        ({ matchers = [ ''severity="warning"'' ]; receiver = "avertissement"; }
          // lib.optionalAttrs (quiet != null) { active_time_intervals = [ "journee" ]; })
      ];
    };
    # Une machine injoignable fait taire ses autres alertes (collecte, journaux…)
    inhibit_rules = [{
      source_matchers = [ ''alertname="MachineInjoignable"'' ];
      target_matchers = [ ''alertname!="MachineInjoignable"'' ];
      equal           = [ "host" ];
    }];
    time_intervals = lib.optional (quiet != null) {
      name           = "journee";
      time_intervals = [{
        times    = [ { start_time = quiet.end; end_time = quiet.start; } ];
        location = quiet.timeZone;
      }];
    };
    inherit receivers;
  };

  relay = "${pkgs.python3}/bin/python3 -I ${./relay.py}";

  hardening = {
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
    UMask                   = "0077";
  };
in
with lib;
with types;
{
  options.shincraft.server.monitoring.alerting = {
    enable = mkEnableOption ''
      alertes : vmalert (métriques et journaux) et Alertmanager ; critiques sur ntfy (SMS Free Mobile
      en secours), avertissements sur ntfy et par e-mail en journée'';

    ntfy = {
      url = mkOption {
        type        = str;
        example     = "https://ntfy.mondomaine.fr";
        description = ''
          Serveur ntfy, à l'adresse publique qu'utilise le téléphone : un envoi en échec signale aussi
          un serveur injoignable depuis Internet, et déclenche le SMS de secours.
        '';
      };
      topic = mkOption {
        type        = str;
        default     = "alertes";
        description = "Sujet ntfy des alertes";
      };
      tokenFile = mkOption {
        type        = nullOr str;
        default     = null;
        description = "Jeton de publication (défaut : secret sops `${ntfySecretName}`, le même que sur le serveur ntfy)";
      };
    };

    sms = {
      enable = mkEnableOption "SMS Free Mobile en secours des alertes critiques, quand ntfy échoue";
      user = mkOption {
        type        = str;
        example     = "12345678";
        description = "Identifiant de l'espace abonné Free Mobile (option « Notifications par SMS » activée)";
      };
      keyFile = mkOption {
        type        = nullOr str;
        default     = null;
        description = "Clé d'identification de l'API (défaut : secret sops `${freeSecretName}`)";
      };
    };

    email = {
      enable = mkEnableOption "e-mail des avertissements, en plus de ntfy";
      to = mkOption {
        type        = str;
        example     = "moi@mondomaine.fr";
        description = "Destinataire";
      };
      from = mkOption {
        type        = str;
        example     = "supervision@mondomaine.fr";
        description = "Expéditeur";
      };
      smarthost = mkOption {
        type        = str;
        example     = "smtp.mondomaine.fr:587";
        description = "Serveur SMTP et port (587 : STARTTLS ; 465 : TLS direct), TLS obligatoire";
      };
      username = mkOption {
        type        = str;
        default     = alerting.email.from;
        defaultText = literalExpression "from";
        description = "Compte SMTP";
      };
      passwordFile = mkOption {
        type        = nullOr str;
        default     = null;
        description = "Mot de passe SMTP (défaut : secret sops `${smtpSecretName}`)";
      };
    };

    heartbeat = {
      enable = mkEnableOption ''
        battement de cœur vers un service externe (healthchecks.io…), qui prévient quand il cesse :
        supervision, hôte ou accès Internet tombés'';
      urlFile = mkOption {
        type        = nullOr str;
        default     = null;
        description = "Adresse à appeler, secrète (défaut : secret sops `${heartbeatSecretName}`)";
      };
      interval = mkOption {
        type        = str;
        default     = "5m";
        description = "Intervalle entre deux battements (période à déclarer sur le service externe)";
      };
    };

    quietHours = mkOption {
      type = nullOr (submodule {
        options = {
          start    = mkOption { type = str; default = "22:00"; description = "Début (HH:MM)"; };
          end      = mkOption { type = str; default = "08:00"; description = "Fin (HH:MM)"; };
          timeZone = mkOption { type = str; default = "Europe/Paris"; description = "Fuseau horaire"; };
        };
      });
      default     = {};
      description = ''
        Heures calmes : les avertissements y attendent la fin (envoyés s'ils sont toujours actifs),
        les alertes critiques partent à toute heure. null : avertissements à toute heure.
      '';
    };

    logSilence = mkOption {
      type        = ints.positive;
      default     = 3600;
      description = "Source de journaux muette (alerte critique) après ce silence, en secondes";
    };
  };

  config = mkIf (cfg.enable && alerting.enable) (mkMerge [
    {
      services.vmalert.instances = {
        metrics = instance "metrics" "prometheus" vmUrl rules.metrics;
        logs    = instance "logs" "vlogs" vlUrl rules.logs;
      };
      environment.etc."vmalert-metrics/rules.yml".source = mkForce (checkedRules "metrics" "prometheus" rules.metrics);
      environment.etc."vmalert-logs/rules.yml".source    = mkForce (checkedRules "logs" "vlogs" rules.logs);

      systemd.services = {
        vmalert-metrics = {
          after         = [ "victoriametrics.service" "alertmanager.service" ];
          wants         = [ "victoriametrics.service" ];
          serviceConfig = hardening;
        };
        vmalert-logs = {
          after         = [ "victoriametrics.service" "victorialogs.service" "alertmanager.service" ];
          wants         = [ "victoriametrics.service" "victorialogs.service" ];
          serviceConfig = hardening;
        };

        alertmanager.serviceConfig.LoadCredential =
          optional alerting.email.enable "smtp-password:${secretPath alerting.email.passwordFile smtpSecretName}"
          ++ optional alerting.heartbeat.enable "heartbeat-url:${secretPath alerting.heartbeat.urlFile heartbeatSecretName}";

        monitoring-alert-relay = {
          description = "Relais des alertes vers ntfy (SMS Free Mobile en secours)";
          wantedBy    = [ "multi-user.target" ];
          wants       = [ "network-online.target" ];
          after       = [ "network-online.target" ];
          environment = {
            RELAY_LISTEN  = relayAddr;
            NTFY_URL      = alerting.ntfy.url;
            NTFY_TOPIC    = alerting.ntfy.topic;
            CLICK_URL     = alertsUrl;
            SSL_CERT_FILE = "${config.security.pki.caBundle}";
          } // optionalAttrs alerting.sms.enable { FREE_MOBILE_USER = alerting.sms.user; };
          serviceConfig = hardening // {
            # AF_UNIX : résolution des noms par nscd, comme le reste du système
            RestrictAddressFamilies = [ "AF_UNIX" "AF_INET" "AF_INET6" ];
            ExecStart      = relay;
            DynamicUser    = true;
            Restart        = "always";
            RestartSec     = "10s";
            LoadCredential = [ "ntfy-token:${secretPath alerting.ntfy.tokenFile ntfySecretName}" ]
              ++ optional alerting.sms.enable "free-mobile-key:${secretPath alerting.sms.keyFile freeSecretName}";
          };
        };
      };

      services.prometheus.alertmanager = {
        enable        = true;
        listenAddress = "127.0.0.1";
        port          = 9093;
        configuration = alertmanagerConfig;
        # Pas de cluster : le port de gossip (9094) resterait ouvert sur toutes les interfaces
        extraFlags    = [ "--cluster.listen-address=" ];
      };

      # Collecte de la chaîne d'alerte elle-même (règles en erreur, envois en échec)
      services.victoriametrics.prometheusConfig.scrape_configs = let
        local = { instance = config.networking.hostName; host = config.networking.hostName; };
        job   = name: addr: { job_name = name; static_configs = [ { targets = [ addr ]; labels = local; } ]; };
      in [
        (job "vmalert-metrics" vmalertAddr.metrics)
        (job "vmalert-logs" vmalertAddr.logs)
        (job "alertmanager" amAddr)
      ];

      # Alertes et silences dans Grafana (Alerting → Groupes d'alertes, Silences)
      services.grafana.provision.datasources.settings.datasources = [{
        name     = amSource;
        uid      = "alertmanager";
        type     = "alertmanager";
        access   = "proxy";
        url      = "http://${amAddr}";
        editable = false;
        jsonData = { implementation = "prometheus"; handleGrafanaManagedAlerts = false; };
      }];

      sops.secrets = mkIf sops (mkMerge [
        (mkIf (alerting.ntfy.tokenFile == null) { ${ntfySecretName}.restartUnits = [ "monitoring-alert-relay.service" ]; })
        (mkIf (alerting.sms.enable && alerting.sms.keyFile == null) {
          ${freeSecretName}.restartUnits = [ "monitoring-alert-relay.service" ];
        })
        (mkIf (alerting.email.enable && alerting.email.passwordFile == null) {
          ${smtpSecretName}.restartUnits = [ "alertmanager.service" ];
        })
        (mkIf (alerting.heartbeat.enable && alerting.heartbeat.urlFile == null) {
          ${heartbeatSecretName}.restartUnits = [ "alertmanager.service" ];
        })
      ]);

      assertions = [{
        assertion = (alerting.ntfy.tokenFile == null
                     || (alerting.sms.enable && alerting.sms.keyFile == null)
                     || (alerting.email.enable && alerting.email.passwordFile == null)
                     || (alerting.heartbeat.enable && alerting.heartbeat.urlFile == null)) -> sops;
        message   = "shincraft.server.monitoring.alerting : fournir les fichiers de secrets ou activer shincraft.system.sops.";
      }];
    }
  ]);
}
