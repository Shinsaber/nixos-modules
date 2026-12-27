{ config, lib, pkgs, ... }:

let
  cfg  = config.shincraft.server.eurooffice;
  sops = config.shincraft.system.sops.enable;

  jwtSecretName   = "eurooffice/jwt-secret";
  environmentFile = if cfg.environmentFile != null then cfg.environmentFile
    else if sops then config.sops.templates."eurooffice.env".path
    else "/run/secrets/eurooffice.env";
in
with lib;
with types;
{
  options.shincraft.server.eurooffice = {
    enable = mkEnableOption "Install Euro-Office Document Server (édition de documents pour Nextcloud, conteneur Podman)";

    hostName = mkOption {
      type        = str;
      example     = "office.example.com";
      description = "Nom de domaine public du Document Server (vhost nginx local)";
    };

    image = mkOption {
      type        = str;
      default     = "ghcr.io/nextcloud-releases/office-documentserver:v9.3.10";
      description = ''
        Image du Document Server, à version fixe. Par défaut : « Nextcloud Office », la version
        d'Euro-Office publiée par Nextcloud pour la production.
      '';
    };

    port = mkOption {
      type        = ints.u16;
      default     = 8086;
      description = "Port local du conteneur (publié sur 127.0.0.1 uniquement)";
    };

    openFirewall = mkOption {
      type        = bool;
      default     = false;
      description = "Ouvrir le port 80 (accès depuis le reverse proxy)";
    };

    environmentFile = mkOption {
      type        = nullOr str;
      default     = null;
      example     = "/var/lib/secrets/eurooffice.env";
      description = ''
        Fichier d'environnement contenant `JWT_SECRET=<secret partagé avec Nextcloud>`.
        Par défaut (`null`) : généré depuis le secret sops `eurooffice/jwt-secret` (même valeur
        côté Nextcloud).
      '';
    };

    allowLocalConnections = mkOption {
      type        = bool;
      default     = false;
      description = ''
        Autoriser le Document Server à télécharger des fichiers depuis des adresses privées :
        nécessaire si le nom de Nextcloud résout vers une IP locale (DNS interne, VPN).
      '';
    };
  };

  config = mkIf cfg.enable {

    # PostgreSQL, RabbitMQ et Redis sont dans l'image. Aucun volume : ils ne contiennent que les
    # sessions d'édition en cours, et une base conservée ne serait pas migrée au changement de version.
    virtualisation.oci-containers.containers.eurooffice = {
      image            = cfg.image;
      environment      = {
        ALLOW_PRIVATE_IP_ADDRESS = boolToString cfg.allowLocalConnections;
      };
      environmentFiles = [ environmentFile ];
      ports            = [ "127.0.0.1:${toString cfg.port}:80" ];
    };

    systemd.services.podman-eurooffice = {
      # Arrêté avant nginx et Nextcloud, dont il a besoin pour enregistrer les documents ouverts
      after   = [ "nginx.service" "phpfpm-nextcloud.service" ];
      # Ferme les sessions et enregistre les documents ouverts (~30 s) avant `podman stop`.
      # < TimeoutStopSec (120 s) ; un échec ne doit pas empêcher l'arrêt.
      preStop = mkBefore ''
        ${pkgs.coreutils}/bin/timeout 90 ${config.virtualisation.podman.package}/bin/podman exec eurooffice documentserver-prepare4shutdown.sh || true
      '';
    };

    sops.secrets = mkIf (sops && cfg.environmentFile == null) {
      ${jwtSecretName} = {};
    };
    sops.templates."eurooffice.env" = mkIf (sops && cfg.environmentFile == null) {
      content      = "JWT_SECRET=${config.sops.placeholder.${jwtSecretName}}\n";
      restartUnits = [ "podman-eurooffice.service" ];
    };

    # Derrière le reverse proxy HTTPS, ce vhost est en HTTP : reprendre le protocole transmis par
    # le proxy, sinon le Document Server génère des liens http:// (« mixed active content »).
    services.nginx = {
      enable = mkDefault true;
      appendHttpConfig = ''
        map $http_x_forwarded_proto $eurooffice_scheme {
          default $http_x_forwarded_proto;
          ""      $scheme;
        }
      '';
      virtualHosts.${cfg.hostName}.locations."/" = {
        proxyPass                = "http://127.0.0.1:${toString cfg.port}";
        proxyWebsockets          = true;
        recommendedProxySettings = false;   # forcerait X-Forwarded-Proto à $scheme
        extraConfig              = ''
          proxy_set_header Host $host;
          proxy_set_header X-Forwarded-Host $host;
          proxy_set_header X-Forwarded-Proto $eurooffice_scheme;
          proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
          client_max_body_size 100m;
        '';
      };
    };

    networking.firewall.allowedTCPPorts = mkIf cfg.openFirewall [ 80 ];

    assertions = [
      {
        assertion = cfg.environmentFile == null -> sops;
        message   = "shincraft.server.eurooffice : définir environmentFile ou activer shincraft.system.sops.";
      }
      {
        assertion = config.virtualisation.oci-containers.backend == "podman";
        message   = "shincraft.server.eurooffice : nécessite virtualisation.oci-containers.backend = \"podman\".";
      }
      {
        assertion = config.shincraft.server.onlyoffice.enable
          -> config.shincraft.server.onlyoffice.hostName != cfg.hostName;
        message   = "shincraft.server.eurooffice : hostName déjà utilisé par shincraft.server.onlyoffice.";
      }
    ];
  };
}
