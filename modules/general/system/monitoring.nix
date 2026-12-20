{ config, lib, ... }:

with lib;
let
  cfg = config.shincraft.system.monitoring;
  exp = config.services.prometheus.exporters;

  # Exporters gérés : node toujours, les autres selon les services présents. Un host peut en couper
  # un avec `services.prometheus.exporters.<nom>.enable = false`.
  managed = [ "node" "fail2ban" "nginx" "postgres" ];
  enabled = filter (name: exp.${name}.enable) managed;

  iptables = addr: if hasInfix ":" addr then "ip6tables" else "iptables";
  urlHost  = addr: if hasInfix ":" addr then "[${addr}]" else addr;
in
{
  config = mkIf cfg.enable (mkMerge [
    {
      shincraft.system.monitoring.target = {
        inherit (cfg) address;
        exporters = genAttrs enabled (name: exp.${name}.port);
      };

      services.prometheus.exporters = {
        # Métriques système et état des unités systemd (service en échec, envoi du journal arrêté…)
        node = {
          enable            = true;
          enabledCollectors = [ "systemd" ];
        };
        # Adresse d'écoute dans `host` (127.0.0.1 par défaut), pas dans `listenAddress` comme les
        # autres : toutes les adresses, comme eux, le pare-feu n'ouvrant le port qu'au serveur
        fail2ban = {
          enable = mkDefault config.services.fail2ban.enable;
          host   = mkDefault "0.0.0.0";
        };
        nginx = {
          enable    = mkDefault config.services.nginx.enable;
          # 127.0.0.1 explicite : `localhost` peut se résoudre en ::1, où la page de statut n'écoute pas
          scrapeUri = "http://127.0.0.1/nginx_status";
        };
        postgres = {
          enable              = mkDefault config.services.postgresql.enable;
          runAsLocalSuperUser = true;
        };
      };

      # Ports des exporters ouverts au seul serveur. Pas d'`openFirewall` : nixpkgs passe le filtre à
      # ip46tables, et une adresse IPv4 en `-s` fait alors échouer le rechargement du pare-feu.
      networking.firewall.extraCommands = concatMapStrings (name:
        "${iptables cfg.server} -A nixos-fw -p tcp --dport ${toString exp.${name}.port} -s ${cfg.server} -j nixos-fw-accept\n"
      ) enabled;

      assertions = [{
        assertion = !config.networking.nftables.enable;
        message   = "shincraft.system.monitoring : seul le pare-feu iptables est géré (networking.nftables.enable = false).";
      }];
    }

    # Page de statut lue par l'exporter nginx (vhost `localhost`, sur toutes les adresses). Pas d'écoute
    # sur 127.0.0.1 seul : nginx y enverrait toutes les requêtes locales, quel que soit leur `Host`.
    # Depuis le réseau, `Host: localhost` n'obtient que 403 sur la page et 444 ailleurs.
    (mkIf exp.nginx.enable {
      services.nginx = {
        statusPage                                  = true;
        virtualHosts.localhost.locations."/".return = "444";
      };
    })

    (mkIf cfg.logs {
      services.journald.upload = {
        enable              = true;
        settings.Upload.URL = "http://${urlHost cfg.server}:${toString cfg.logsPort}/insert/journald";
      };
      # Serveur injoignable : nouvel essai toutes les 30 s au lieu de 3 s (chaque échec s'écrit dans
      # le journal). L'envoi reprend au curseur enregistré, sans perte tant que le journal local le garde.
      systemd.services.systemd-journal-upload.serviceConfig.RestartSec = mkForce "30s";
    })
  ]);
}
