# Serveur de supervision derrière le reverse proxy : VictoriaMetrics, VictoriaLogs et Grafana (SSO Kanidm),
# agent sur lui-même (cible lue dans sa propre configuration), réception du journal et du syslog filtrée,
# sauvegarde horaire avec restauration des bases vides, API de Proxmox et d'un routeur RouterOS.
{
  server = true;

  module = { config, pkgs, ... }: {
    networking.hostName = "monitoring";
    # Routeur désigné par son nom : API sur une adresse, syslog envoyé depuis une autre
    networking.hosts = { "192.168.1.1" = [ "routeur" ]; "192.168.9.1" = [ "routeur" ]; };
    fileSystems."/" = { device = "/dev/disk/by-label/root"; fsType = "ext4"; };
    boot.loader.grub.device = "/dev/sda";

    shincraft.system = {
      monitoring = { enable = true; server = "192.168.1.20"; address = "192.168.1.20"; };
      backup = {
        enable   = true;
        bucket   = "monitoring";
        hostname = "s3.example.com";
        region   = "gra";
        key      = "AKIATEST";
      };
    };

    shincraft.server = {
      reverseProxies = [ "192.168.1.10" ];
      monitoring = {
        enable       = true;
        hostName     = "monitoring.mondomaine.fr";
        openFirewall = true;
        targets = {
          # Comme dans le dépôt des hosts, où la cible est lue dans nixosConfigurations
          monitoring = config.shincraft.system.monitoring.target;
          proxy      = { address = "192.168.1.10"; exporters = { node = 9100; fail2ban = 9191; }; };
          v6         = { address = "fd00::30"; exporters = { node = 9100; }; };
        };
        logs = {
          allowFrom        = [ "192.168.1.5" ];
          syslog.allowFrom = [ "192.168.9.1" ];
        };
        grafana.oidc = {
          enable    = true;
          kanidmUrl = "https://idm.mondomaine.fr";
          ssoOnly   = true;
        };
        # Hôte Proxmox (certificat d'origine) et routeur RouterOS (API-SSL)
        proxmox = { enable = true; address = "192.168.1.5"; caFile = pkgs.writeText "pve-root-ca.pem" "CA"; };
        routers.routeur = { address = "routeur"; caFile = pkgs.writeText "routeur-ca.crt" "CA"; };
        # Alertes : tous les canaux (ntfy, SMS de secours, e-mail, battement de cœur)
        alerting = {
          enable    = true;
          ntfy.url  = "https://ntfy.mondomaine.fr";
          sms       = { enable = true; user = "12345678"; };
          email     = { enable = true; to = "moi@mondomaine.fr"; from = "supervision@mondomaine.fr"; smarthost = "smtp.mondomaine.fr:587"; };
          heartbeat.enable = true;
        };
      };
    };
  };

  checks = { config, lib, extendModules }:
    let
      vm      = config.services.victoriametrics;
      vl      = config.services.victorialogs;
      grafana = config.services.grafana.settings;
      oauth   = grafana."auth.generic_oauth";
      jobs    = lib.listToAttrs (map (j: lib.nameValuePair j.job_name j) vm.prometheusConfig.scrape_configs);
      target  = job: instance: (lib.findFirst (s: s.labels.instance == instance) { targets = []; } jobs.${job}.static_configs).targets;
      fw      = config.networking.firewall.extraCommands;
      ingest  = config.services.nginx.virtualHosts.monitoring-logs;
      upload  = ingest.locations."= /insert/journald/upload".extraConfig;
      creds   = config.systemd.services.grafana.serviceConfig.LoadCredential;
      restic  = config.services.restic.backups.monitoring;
      secrets = [ "grafana/admin-password" "grafana/secret-key" "oidc/grafana" "backup/s3-secret" "backup/monitoring-password"
                  "ntfy/monitoring-token" "alerting/free-mobile-key" "alerting/smtp-password" "alerting/heartbeat-url" ];
      am      = config.services.prometheus.alertmanager;
      route   = am.configuration.route;
      routeOf = m: lib.findFirst (r: r.matchers == [ m ]) {} route.routes;
      relay   = config.systemd.services.monitoring-alert-relay;
      vmalert = config.services.vmalert.instances;
      alertes = lib.concatMap (g: map (r: r.alert) g.rules);
      cred    = name: config.sops.secrets.${name}.path;
    in {
      # Agent : node avec l'état systemd, nginx (servi par le module serveur), pas de fail2ban ici
      agentCible        = config.shincraft.system.monitoring.target == { address = "192.168.1.20"; exporters = { node = 9100; nginx = 9113; }; };
      agentNode         = config.services.prometheus.exporters.node.enabledCollectors == [ "systemd" ]
                          && !config.services.prometheus.exporters.fail2ban.enable;
      # Ports des exporters ouverts au seul serveur, jamais par ip46tables (IPv4 en -s)
      agentPareFeu      = lib.hasInfix "iptables -A nixos-fw -p tcp --dport 9100 -s 192.168.1.20 -j nixos-fw-accept" fw
                          && lib.hasInfix "iptables -A nixos-fw -p tcp --dport 9113 -s 192.168.1.20 -j nixos-fw-accept" fw
                          && !lib.hasInfix "ip46tables -A nixos-fw -p tcp -m tcp --dport 9100" fw
                          && !config.services.prometheus.exporters.node.openFirewall;
      # Page de statut nginx en 127.0.0.1 seulement, lue par l'exporter sans passer par ::1
      agentNginxStatut  = config.services.nginx.statusPage
                          # Écoute de nixpkgs gardée (toutes les adresses) : 127.0.0.1 seul capterait les requêtes locales
                          && !(lib.elem "127.0.0.1" config.services.nginx.virtualHosts.localhost.listenAddresses)
                          && config.services.nginx.virtualHosts.localhost.locations."/".return == "444"
                          && config.services.prometheus.exporters.nginx.scrapeUri == "http://127.0.0.1/nginx_status";
      agentJournal      = config.services.journald.upload.enable
                          && config.services.journald.upload.settings.Upload.URL == "http://192.168.1.20:9429/insert/journald"
                          && config.systemd.services.systemd-journal-upload.serviceConfig.RestartSec == "30s";

      # Un job par exporter, cibles nommées par machine (IPv6 entre crochets) ; bases et Grafana en local
      collecte          = target "node" "proxy" == [ "192.168.1.10:9100" ] && target "node" "v6" == [ "[fd00::30]:9100" ]
                          && target "nginx" "monitoring" == [ "192.168.1.20:9113" ] && target "fail2ban" "proxy" == [ "192.168.1.10:9191" ]
                          && target "victorialogs" "monitoring" == [ "127.0.0.1:9428" ] && target "grafana" "monitoring" == [ "127.0.0.1:3000" ];
      retentionUnAn     = vm.retentionPeriod == "1y" && lib.elem "-retentionPeriod=1y" vl.extraOptions
                          && lib.elem "-retention.maxDiskUsagePercent=90" vl.extraOptions
                          && lib.elem "-journald.includeEntryMetadata" vl.extraOptions;
      basesEnLocal      = vm.listenAddress == "127.0.0.1:8428" && vl.listenAddress == "127.0.0.1:9428"
                          && grafana.server.http_addr == "127.0.0.1";
      # API d'administration protégées par une clé générée sur la machine
      clesAdmin         = lib.elem "-partitionManageAuthKey=file:///run/credentials/victorialogs.service/admin-key" vl.extraOptions
                          && lib.elem "-deleteAuthKey=file:///run/credentials/victoriametrics.service/admin-key" vm.extraOptions
                          && lib.elem "-snapshotAuthKey=file:///run/credentials/victoriametrics.service/admin-key" vm.extraOptions
                          && lib.elem "admin-key:/var/lib/shincraft-monitoring/admin.key" config.systemd.services.victorialogs.serviceConfig.LoadCredential
                          && lib.elem "victorialogs.service" config.systemd.services.monitoring-admin-key.requiredBy;
      syslogUdp         = lib.all (f: lib.elem f vl.extraOptions) [
                            "-syslog.listenAddr.udp=:5514" "-syslog.useRemoteIP.udp=true" "-syslog.useLocalTimestamp.udp=true" ];

      # Réception du journal : sources autorisées, seule l'adresse d'envoi exposée, IP de l'expéditeur imposée
      ingestionNginx    = lib.all (a: lib.hasInfix "allow ${a};" ingest.extraConfig) [ "192.168.1.20" "192.168.1.10" "fd00::30" "192.168.1.5" ]
                          && lib.hasInfix "deny all;" ingest.extraConfig && lib.hasInfix "access_log off;" ingest.extraConfig
                          && ingest.locations."/".return == "404"
                          && lib.hasInfix "proxy_request_buffering off;" upload && lib.hasInfix "proxy_pass_request_headers off;" upload
                          && lib.hasInfix ''proxy_set_header VL-Extra-Fields "remote_ip=$remote_addr";'' upload
                          && lib.hasInfix "rewrite ^ /insert/journald/upload? break;" upload;
      ingestionPareFeu  = lib.hasInfix "iptables -A nixos-fw -p tcp --dport 9429 -s 192.168.1.5 -j nixos-fw-accept" fw
                          && lib.hasInfix "ip6tables -A nixos-fw -p tcp --dport 9429 -s fd00::30 -j nixos-fw-accept" fw
                          && lib.hasInfix "iptables -A nixos-fw -p udp --dport 5514 -s 192.168.9.1 -j nixos-fw-accept" fw
                          && lib.sort lib.lessThan (lib.unique config.networking.firewall.allowedTCPPorts) == [ 80 ]
                          && config.networking.firewall.allowedUDPPorts == [];
      # Grafana derrière le proxy : port 80 au seul reverse proxy, /metrics non publié
      grafanaProxy      = lib.hasInfix "iptables -I nixos-fw -p tcp --dport 80 -s 192.168.1.10 -j nixos-fw-accept" fw
                          && config.services.nginx.virtualHosts."monitoring.mondomaine.fr".locations."= /metrics".return == "404"
                          && grafana.server.root_url == "https://monitoring.mondomaine.fr/";
      grafanaOidc       = oauth.use_pkce && oauth.auto_login && grafana.auth.disable_login_form
                          && oauth.auth_url == "https://idm.mondomaine.fr/ui/oauth2"
                          && oauth.api_url == "https://idm.mondomaine.fr/oauth2/openid/grafana/userinfo"
                          && oauth.role_attribute_path == "\"'Admin'\"";
      # Secrets passés en credentials systemd ; rien n'est envoyé à l'extérieur
      grafanaSecrets    = creds == [
                            "admin-password:${config.sops.secrets."grafana/admin-password".path}"
                            "secret-key:${config.sops.secrets."grafana/secret-key".path}"
                            "oidc-secret:${config.sops.secrets."oidc/grafana".path}"
                          ]
                          && grafana.security.secret_key == "$__file{/run/credentials/grafana.service/secret-key}"
                          && !grafana.snapshots.external_enabled && !grafana.analytics.reporting_enabled;
      grafanaSources    = lib.sort lib.lessThan (map (d: d.uid) config.services.grafana.provision.datasources.settings.datasources)
                          == [ "alertmanager" "victorialogs" "victoriametrics" ]
                          && lib.all (n: lib.any (p: p.pname == n) config.services.grafana.declarativePlugins)
                               [ "prometheus" "victoriametrics-logs-datasource" ];
      # Tableaux des exporters présents dans les cibles seulement (pas de PostgreSQL ici), vue
      # d'ensemble en page d'accueil
      grafanaTableaux   = let path = (lib.head config.services.grafana.provision.dashboards.settings.providers).options.path; in
                          path.files == [ "fail2ban.json" "mikrotik.json" "nginx.json" "node-exporter-full.json" "proxmox.json"
                                          "victorialogs.json" "victoriametrics.json" "vue-d-ensemble.json" ]
                          && grafana.dashboards.default_home_dashboard_path == "${path}/vue-d-ensemble.json";
      # Sources de journaux nommées : cibles par leur adresse, routeur par toutes les adresses de son nom
      grafanaNoms       = (lib.head config.services.grafana.provision.dashboards.settings.providers).options.path.hostNames == {
                            "192.168.1.20" = "monitoring"; "192.168.1.10" = "proxy"; "fd00::30" = "v6";
                            "192.168.1.5" = "proxmox"; "192.168.1.1" = "routeur"; "192.168.9.1" = "routeur";
                          };
      secretsSops       = lib.all (n: config.sops.secrets ? ${n}) secrets;

      # Alertes : deux vmalert (métriques, journaux) vers Alertmanager, état gardé dans VictoriaMetrics
      alerteRegles      = vmalert.metrics.settings."datasource.url" == "http://127.0.0.1:8428"
                          && vmalert.logs.settings."datasource.url" == "http://127.0.0.1:9428"
                          && vmalert.logs.settings."rule.defaultRuleType" == "vlogs"
                          && vmalert.metrics.settings."remoteWrite.url" == "http://127.0.0.1:8428"
                          && lib.all (a: lib.elem a (alertes vmalert.metrics.rules.groups)) [
                               "Watchdog" "MachineInjoignable" "DisquePlein" "SauvegardeEnEchec" "SauvegardeAbsente"
                               "InviteProxmoxArrete" "PurgeDesJournauxProche" "NotificationEnEchec" "RouteurInjoignable" ]
                          && alertes vmalert.logs.rules.groups == [ "SourceMuette" ];
      # Routeur muet : une règle par routeur, nommée comme lui (mktxp répond même sans le routeur)
      alerteRouteur     = let r = lib.findFirst (r: r.alert == "RouteurInjoignable") null
                                    (lib.concatMap (g: g.rules) vmalert.metrics.rules.groups); in
                          r.labels.host == "routeur" && lib.hasInfix ''routerboard_name="routeur"'' r.expr;
      # Source muette nommée d'après son adresse (routeur : ses deux adresses de networking.hosts)
      alerteNomSource   = let host = (lib.head (lib.head vmalert.logs.rules.groups).rules).labels.host; in
                          lib.hasInfix ''eq $labels.remote_ip "192.168.9.1" }}routeur'' host
                          && lib.hasInfix ''eq $labels.remote_ip "192.168.1.20" }}monitoring'' host;
      # Critiques à toute heure, avertissements en journée, battement de cœur à part ; machine
      # injoignable qui fait taire le reste de ses alertes ; pas de port de cluster
      alerteRoutage     = (routeOf ''severity="critical"'').receiver == "critique"
                          && (routeOf ''severity="warning"'').active_time_intervals == [ "journee" ]
                          && (routeOf ''alertname="Watchdog"'').repeat_interval == "5m"
                          && am.configuration.time_intervals == [ { name = "journee"; time_intervals = [ {
                               times = [ { start_time = "08:00"; end_time = "22:00"; } ]; location = "Europe/Paris"; } ]; } ]
                          && (lib.head am.configuration.inhibit_rules).equal == [ "host" ]
                          && am.listenAddress == "127.0.0.1" && lib.elem "--cluster.listen-address=" am.extraFlags;
      alerteCanaux      = let r = lib.listToAttrs (map (x: lib.nameValuePair x.name x) am.configuration.receivers); in
                          (lib.head r.critique.webhook_configs).url == "http://127.0.0.1:9095/critique"
                          && (lib.head r.avertissement.email_configs).to == "moi@mondomaine.fr"
                          # E-mail en texte, avec le lien vers Grafana (pas l'adresse locale d'Alertmanager)
                          && (lib.head r.avertissement.email_configs).html == ""
                          && lib.hasInfix "https://monitoring.mondomaine.fr/alerting/groups?alertmanager=Alertmanager\n"
                               (lib.head r.avertissement.email_configs).text
                          && (lib.head r.battement.webhook_configs).url_file == "/run/credentials/alertmanager.service/heartbeat-url"
                          && am.configuration.global.smtp_auth_password_file == "/run/credentials/alertmanager.service/smtp-password";
      # Secrets en credentials : relais (ntfy, Free Mobile) et Alertmanager (SMTP, battement)
      alerteSecrets     = relay.serviceConfig.LoadCredential == [ "ntfy-token:${cred "ntfy/monitoring-token"}"
                                                                  "free-mobile-key:${cred "alerting/free-mobile-key"}" ]
                          && config.systemd.services.alertmanager.serviceConfig.LoadCredential == [
                               "smtp-password:${cred "alerting/smtp-password"}" "heartbeat-url:${cred "alerting/heartbeat-url"}" ]
                          && relay.environment.FREE_MOBILE_USER == "12345678"
                          && relay.environment.NTFY_URL == "https://ntfy.mondomaine.fr"
                          && relay.serviceConfig.DynamicUser && relay.serviceConfig.ProtectSystem == "strict";
      # Chaîne d'alerte collectée, alertes et silences visibles dans Grafana
      alerteCollecte    = target "alertmanager" "monitoring" == [ "127.0.0.1:9093" ]
                          && target "vmalert-logs" "monitoring" == [ "127.0.0.1:8881" ]
                          # Source nommée comme dans le lien des notifications (Grafana la cherche par son nom)
                          && lib.any (d: d.type == "alertmanager" && d.name == "Alertmanager")
                               config.services.grafana.provision.datasources.settings.datasources
                          && relay.environment.CLICK_URL == "https://monitoring.mondomaine.fr/alerting/groups?alertmanager=Alertmanager";

      # Proxmox : exporter local, jeton en credential, configuration écrite au démarrage ; l'API est
      # passée en paramètre `target` à l'exporter
      proxmoxApi        = let s = config.systemd.services.prometheus-pve-exporter.serviceConfig; job = jobs.pve; in
                          s.LoadCredential == [ "token:${config.sops.secrets."pve/token".path}" ]
                          && lib.hasInfix "--config.file /run/prometheus-pve-exporter/pve.yml" s.ExecStart
                          && lib.hasInfix "--web.listen-address 127.0.0.1:9221" s.ExecStart
                          && job.metrics_path == "/pve" && target "pve" "proxmox" == [ "192.168.1.5" ]
                          && lib.any (r: r.replacement or "" == "127.0.0.1:9221") job.relabel_configs;
      # RouterOS : mktxp local, mot de passe en credential
      routeurMktxp      = let s = config.systemd.services.mktxp.serviceConfig; in
                          s.LoadCredential == [ "routeur:${config.sops.secrets."routeros/routeur-password".path}" ]
                          && s.DynamicUser && s.ProtectSystem == "strict"
                          && target "mktxp" "monitoring" == [ "127.0.0.1:49090" ];

      # Sauvegarde horaire (startAt propre au job), restauration avant le démarrage des bases
      sauvegarde        = restic.timerConfig.OnCalendar == "hourly"
                          && restic.paths == [ "/var/lib/shincraft-monitoring/backup" ]
                          && restic.extraBackupArgs == [ "--ignore-ctime" ]
                          && lib.hasInfix "monitoring-backup-prepare" restic.backupPrepareCommand
                          && lib.elem "monitoring-restore.service" config.systemd.services.restic-backups-monitoring.after;
      restauration      = let r = config.systemd.services.monitoring-restore; in
                          lib.all (s: lib.elem s r.requiredBy && lib.elem s r.before)
                            [ "victoriametrics.service" "victorialogs.service" "grafana.service" ];
      sansRestauration  = let c = (extendModules { modules = [ { shincraft.server.monitoring.restoreOnEmpty = false; } ]; }).config; in
                          !(c.systemd.services ? monitoring-restore);
    };
}
