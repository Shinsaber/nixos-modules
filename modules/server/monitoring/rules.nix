# Règles d'alerte de vmalert : métriques (MetricsQL) et journaux (LogsQL). Étiquette `severity` :
# `critical` (ntfy, SMS en secours, à toute heure) ou `warning` (ntfy et e-mail, en journée).
# `summary` est le texte de la notification ; `host` sert au regroupement et à l'inhibition.
{ lib, cfg, hostNames }:

let
  alerting = cfg.alerting;

  rule = alert: severity: for: expr: summary: {
    inherit alert expr;
    for         = for;
    labels      = { inherit severity; };
    annotations = { inherit summary; };
  };

  # Systèmes de fichiers réels : ni mémoire, ni pseudo-systèmes, ni montages FUSE (rclone…)
  fs   = ''fstype!~"tmpfs|ramfs|devtmpfs|overlay|squashfs|iso9660|nsfs|fuse.*"'';
  used = "100 * (1 - node_filesystem_avail_bytes{${fs}} / node_filesystem_size_bytes{${fs}})";
  pct  = ''{{ printf "%.0f" $value }} %'';

  restic = ''name=~"restic-backups-.+[.](service|timer)"'';

  # Nom de la machine d'après l'adresse d'envoi des journaux (sinon l'adresse elle-même)
  hostOfIp = lib.foldr (ip: rest: ''{{ if eq $labels.remote_ip "${ip}" }}${hostNames.${ip}}{{ else }}${rest}{{ end }}'')
    "{{ $labels.remote_ip }}" (lib.attrNames hostNames);
in
{
  metrics = [
    {
      name     = "supervision";
      interval = "1m";
      rules = [
        # Battement de cœur : toujours active, envoyée au service externe tant que tout marche
        (rule "Watchdog" "none" "0s" "vector(1)" "Battement de cœur de la supervision")

        (rule "MachineInjoignable" "critical" "5m" ''up{job="node"} == 0''
          "{{ $labels.host }} : machine injoignable")
        (rule "CollecteEnEchec" "warning" "10m" ''up{job!="node"} == 0''
          "{{ $labels.host }} : collecte {{ $labels.job }} en échec")

        (rule "DisquePlein" "critical" "5m" "${used} > 90"
          "{{ $labels.host }} : {{ $labels.mountpoint }} plein à ${pct}")
        (rule "DisquePresquePlein" "warning" "30m" "${used} > 80 <= 90"
          "{{ $labels.host }} : {{ $labels.mountpoint }} plein à ${pct}")

        (rule "SauvegardeEnEchec" "critical" "0s"
          ''node_systemd_unit_state{${restic}, state="failed"} == 1''
          "{{ $labels.host }} : sauvegarde {{ $labels.name }} en échec")
        # Une sauvegarde qui n'a jamais tourné (horodatage nul, juste après l'installation) est ignorée
        (rule "SauvegardeAbsente" "critical" "10m"
          ''time() - node_systemd_timer_last_trigger_seconds{${restic}} > 26 * 3600 and node_systemd_timer_last_trigger_seconds > 0''
          "{{ $labels.host }} : aucune sauvegarde {{ $labels.name }} depuis {{ $value | humanizeDuration }}")

        (rule "UniteEnEchec" "warning" "5m"
          ''node_systemd_unit_state{state="failed", name!~"restic-backups-.+"} == 1''
          "{{ $labels.host }} : {{ $labels.name }} en échec")

        # VM ou conteneur Proxmox arrêté alors qu'il démarre avec l'hôte
        (rule "InviteProxmoxArrete" "critical" "5m"
          ''(pve_up{id=~"(qemu|lxc)/.+"} == 0) * on(id) group_left(name) pve_guest_info and on(id) pve_onboot_status == 1''
          "{{ $labels.host }} : {{ $labels.name }} ({{ $labels.id }}) arrêté")

        # La chaîne d'alerte elle-même : règle impossible à évaluer, notification impossible à envoyer
        (rule "RegleEnErreur" "warning" "0s"
          "increase(vmalert_alerting_rules_errors_total[15m]) > 0"
          "Supervision : règle {{ $labels.alertname }} impossible à évaluer ({{ $labels.job }})")
        (rule "NotificationEnEchec" "warning" "0s"
          "increase(alertmanager_notifications_failed_total[15m]) > 0"
          "Supervision : envoi {{ $labels.integration }} en échec")
      ]
      # mktxp répond même quand un routeur ne répond plus : seules les métriques du routeur manquent
      ++ lib.mapAttrsToList (name: _:
        (rule "RouteurInjoignable" "warning" "10m" ''absent(mktxp_system_uptime{routerboard_name="${name}"})''
          "${name} : API du routeur sans réponse (mktxp)") // {
          labels = { severity = "warning"; host = name; };
        }) cfg.routers
      ++ lib.optional (cfg.logs.maxDiskUsagePercent != null)
        # VictoriaLogs supprime les jours les plus anciens au seuil : la conservation raccourcit
        (rule "PurgeDesJournauxProche" "critical" "15m"
          ''100 * (1 - vl_free_disk_space_bytes{job="victorialogs"} / vl_total_disk_space_bytes{job="victorialogs"}) > ${toString (cfg.logs.maxDiskUsagePercent - 5)}''
          "{{ $labels.host }} : disque des journaux à ${pct}, purge des plus anciens à ${toString cfg.logs.maxDiskUsagePercent} %");
    }
  ];

  logs = [
    {
      name     = "journaux";
      interval = "5m";
      rules = [
        # Sources vues sur 7 jours, sans journal depuis `logSilence` secondes ; valeur : leur silence
        ((rule "SourceMuette" "critical" "0s"
          ("_time:7d | stats by (remote_ip) max(_time) as dernier"
           + " | math round((now() - dernier) / 1e9) as silence"
           + " | filter silence:>${toString alerting.logSilence} | fields remote_ip, silence")
          "{{ $labels.host }} : aucun journal depuis {{ $value | humanizeDuration }}") // {
          labels = { severity = "critical"; host = hostOfIp; };
        })
      ];
    }
  ];
}
