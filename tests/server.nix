# Serveur : VM Proxmox UEFI avec disko, tous les services, firewall fermé sauf nginx, SSH filtré par réseau.
{
  server = true;

  module = { ... }: {
    networking.hostName = "srv";

    shincraft = {
      system.proxmoxGuest = {
        enable      = true;
        firmware    = "uefi";
        disko       = true;
        rootSshKeys = [ "ssh-ed25519 AAAATEST moi@poste" ];
      };
      system.ssh.allowFrom = [ "192.168.1.0/24" "fd00::/8" ];   # SSH activé par proxmoxGuest
      # Agent de supervision : exporters fail2ban, nginx et PostgreSQL ajoutés d'après les services
      system.monitoring = { enable = true; server = "192.168.1.20"; address = "192.168.1.10"; };
      system.backup = {
        enable   = true;
        bucket   = "backups";
        hostname = "s3.example.com";
        region   = "gra";
        key      = "AKIATEST";
      };
      shell.zsh.enable = true;   # sans tmux : fzf-tab doit quand même être chargé
      shell.nixvim = { enable = true; light = true; };

      server = {
        nginx = {
          enable = true;
          mail   = "admin@mondomaine.fr";
          domain."mondomaine.fr" = {
            files = { host = "192.168.1.20"; maxBodySize = "16G"; readTimeout = "300s"; allowFrom = [ "10.8.0.0/24" ]; };
            idm   = { host = "192.168.1.30"; port = 8443; protocol = "https"; };
            ntfy  = { host = "127.0.0.1"; port = 2586; };   # ntfy sur cette machine (vhost = false)
          };
          fail2ban = { enable = true; ignoreIP = [ "192.168.1.0/24" ]; maxRetry = 30; };
        };
        jellyfin.enable     = true;   # openFirewall false par défaut
        transmission.enable = true;
        nextcloud = {
          enable   = true;
          hostName = "cloud.mondomaine.fr";
          apps     = [ "calendar" ];
          s3 = { enable = true; bucket = "nextcloud"; hostname = "s3.example.com"; region = "gra"; key = "AKIATEST"; };
          oidc = {
            enable       = true;
            discoveryUri = "https://idm.mondomaine.fr/oauth2/openid/nextcloud/.well-known/openid-configuration";
            ssoOnly      = true;
          };
          onlyoffice = { enable = true; documentServerUrl = "https://office.mondomaine.fr/"; };
        };
        kanidm = {
          enable = true;
          domain = "idm.mondomaine.fr";
          oauth2.nextcloud = {
            displayName   = "Nextcloud";
            originUrl     = "https://cloud.mondomaine.fr/apps/user_oidc/code";
            originLanding = "https://cloud.mondomaine.fr";
          };
        };
        onlyoffice = { enable = true; hostName = "office.mondomaine.fr"; };
        eurooffice = { enable = true; hostName = "euro.mondomaine.fr"; allowLocalConnections = true; };
        collectionnard = {
          enable         = true;
          hostName       = "colec.mondomaine.fr";
          trustedProxies = [ "192.168.1.10" ];
          settings       = { MEMBER_INVITES = "true"; };
        };
        romm = {
          enable        = true;
          rommDataPath  = "/srv/romm";
          screenscraper = { enable = true; user = "moi"; };
        };
        # Notifications : un lecteur (mot de passe), un service qui publie (jeton seul)
        ntfy = {
          enable   = true;
          hostName = "ntfy.mondomaine.fr";
          vhost    = false;
          users = {
            moi        = { topics.alertes = "read-only"; };
            monitoring = { password = false; token = true; topics.alertes = "write-only"; };
          };
        };
      };
    };
  };

  checks = { config, pkgs, lib, extendModules }:
    let
      ports    = lib.sort lib.lessThan (lib.unique config.networking.firewall.allowedTCPPorts);
      vhosts   = config.services.nginx.virtualHosts;
      files    = vhosts."files.mondomaine.fr".locations."/";
      secrets  = [
        "romm/db-password" "romm/screenscraper-password" "backup/s3-secret" "backup/nextcloud-password"
        "backup/kanidm-password" "backup/romm-password" "kanidm/admin-password" "oidc/nextcloud"
        "nextcloud/s3-secret" "onlyoffice/jwt-secret" "eurooffice/jwt-secret" "collectionnard/jwt-secret" "backup/collectionnard-password"
        "ntfy/moi-password-hash" "ntfy/monitoring-token"
      ];
    in {
      # Variante légère de Neovim : LSP des serveurs seulement
      nixvimLeger      = lib.any (p: p ? config.plugins.lsp && (let c = p.config.plugins; in
                           c.lsp.servers.nil_ls.enable && !c.lsp.servers.rust_analyzer.enable && !c.claudecode.enable))
                         config.environment.systemPackages;
      # ntfy derrière le proxy de la machine : accès refusé sans compte, secrets en credentials,
      # configuration complète écrite au démarrage ; pas de vhost local (celui du sous-domaine sert,
      # sans tampon pour les abonnements en flux continu)
      ntfy              = let s = config.services.ntfy-sh; u = config.systemd.services.ntfy-sh.serviceConfig; in
                          s.settings.auth-default-access == "deny-all" && s.settings.base-url == "https://ntfy.mondomaine.fr"
                          && s.settings.listen-http == "127.0.0.1:2586" && s.settings.behind-proxy
                          && u.ExecStart == "${s.package}/bin/ntfy serve -c /run/ntfy-sh/server.yml"
                          && u.LoadCredential == [ "moi-password:${config.sops.secrets."ntfy/moi-password-hash".path}"
                                                   "monitoring-token:${config.sops.secrets."ntfy/monitoring-token".path}" ]
                          && vhosts."ntfy.mondomaine.fr".locations."/".proxyPass == "http://127.0.0.1:2586"
                          && lib.hasInfix "proxy_buffering off;" vhosts."ntfy.mondomaine.fr".locations."/".extraConfig
                          && !(config.sops.secrets ? "ntfy/monitoring-password-hash");
      # Sur une autre machine que le proxy : vhost local sans tampon (abonnements en flux continu)
      ntfyVhost         = let c = (extendModules { modules = [ { shincraft.server.ntfy = {
                            vhost = lib.mkForce true; hostName = lib.mkForce "push.mondomaine.fr"; }; } ]; }).config; in
                          lib.hasInfix "proxy_buffering off;" c.services.nginx.virtualHosts."push.mondomaine.fr".locations."/".extraConfig;
      firewallFerme     = ports == [ 80 443 8095 ];   # nginx et RomM (openFirewall par défaut) ; SSH filtré par réseau
      # Sans ageKeyFile, sops déchiffre toujours avec la clé SSH host
      sopsCleSsh        = config.sops.age.sshKeyPaths == [ "/etc/ssh/ssh_host_ed25519_key" ] && config.sops.age.keyFile == null;
      # SSH durci (activé par proxmoxGuest) : clés déclarées dans Nix uniquement, échange de clés post-quantique
      sshDurci          = let s = config.services.openssh; in
                          s.enable && !s.settings.PasswordAuthentication && !s.settings.KbdInteractiveAuthentication
                          && !s.authorizedKeysInHomedir && !s.openFirewall
                          && map (k: k.type) s.hostKeys == [ "mldsa44-ed25519" "ed25519" ]
                          && s.settings.KexAlgorithms == [ "mlkem768x25519-sha256" "sntrup761x25519-sha512" "sntrup761x25519-sha512@openssh.com" ]
                          && s.settings.PubkeyAcceptedAlgorithms == "ssh-mldsa44-ed25519,ssh-ed25519,sk-ssh-ed25519@openssh.com,sk-ecdsa-sha2-nistp256@openssh.com"
                          && !(s.settings ? RequiredRSASize);
      sshAllowFrom      = let c = config.networking.firewall.extraCommands; in
                          lib.hasInfix "iptables -A nixos-fw -p tcp --dport 22 -s 192.168.1.0/24 -j nixos-fw-accept" c
                          && lib.hasInfix "ip6tables -A nixos-fw -p tcp --dport 22 -s fd00::/8 -j nixos-fw-accept" c;
      # Clé d'un type non accepté : l'évaluation échoue en affichant la clé et les exigences
      sshCleRefusee     = let
                            c = (extendModules { modules = [ {
                              shincraft.system.proxmoxGuest.rootSshKeys = lib.mkForce [ "ssh-rsa AAAATEST ancien@poste" ];
                            } ]; }).config;
                          in lib.any (a: !a.assertion && lib.hasInfix "root : ssh-rsa ancien@poste" a.message
                                         && lib.hasInfix "ssh-keygen -t mldsa44-ed25519" a.message) c.assertions;
      # Clé hybride post-quantique acceptée (type reconnu malgré une clé publique de ~1 800 caractères)
      sshCleHybride     = let
                            c = (extendModules { modules = [ {
                              shincraft.system.proxmoxGuest.rootSshKeys = lib.mkForce [ "ssh-mldsa44-ed25519 AAAAE3NzaC1tbGRzYTQ0TEST moi@poste" ];
                            } ]; }).config;
                          in lib.all (a: a.assertion || !lib.hasPrefix "shincraft.system.ssh" a.message) c.assertions;
      vaapiParJellyfin  = config.shincraft.system.vaapi
                          && lib.elem "intel-vaapi-driver" (map (p: p.pname) config.hardware.graphics.extraPackages);
      uefiDisko         = config.boot.loader.systemd-boot.enable
                          && config.disko.devices.disk.main.content.partitions ? ESP
                          && config.fileSystems."/".fsType == "ext4";
      rootParCle        = config.users.users.root.openssh.authorizedKeys.keys == [ "ssh-ed25519 AAAATEST moi@poste" ];
      fzfTabSansTmux    = lib.hasInfix "fzf-tab" config.programs.zsh.promptInit && !config.programs.tmux.enable;
      # Ni kube ni docker : aucun plugin, alias ni compdef qui en dépende
      zshSansKube       = !lib.any (p: lib.elem p config.programs.zsh.ohMyZsh.plugins) [ "helm" "kubectl" "terraform" "docker" ]
                          && !(config.programs.zsh.shellAliases ? kubectl)
                          && !lib.hasInfix "kubecolor" config.environment.etc.zshrc.text;
      nginxAllowFrom    = lib.hasInfix "allow 10.8.0.0/24;" files.extraConfig && lib.hasInfix "deny all;" files.extraConfig
                          && lib.hasInfix "client_max_body_size 16G;" files.extraConfig && lib.hasInfix "proxy_read_timeout 300s;" files.extraConfig;
      nginxBackendHttps = lib.hasPrefix "https://" vhosts."idm.mondomaine.fr".locations."/".proxyPass;
      fail2banNginx     = config.services.fail2ban.enable
                          && lib.all (j: config.services.fail2ban.jails ? ${j}) [ "nginx-scan" "nginx-sensitive" "nginx-botsearch" "nginx-bad-request" "nginx-forbidden" "nginx-limit-req" "sshd" ]
                          && config.services.fail2ban.jails.nginx-scan.settings.maxretry == 30
                          && lib.hasInfix "192.168.1.0/24" config.services.fail2ban.jails.DEFAULT.settings.ignoreip
                          && config.environment.etc ? "fail2ban/filter.d/nginx-scan.conf"
                          && lib.hasInfix ''/remote\.php/dav/'' config.services.fail2ban.jails.nginx-scan.filter.Definition.ignoreregex
                          && lib.hasInfix ''/remote\.php/dav/'' config.services.fail2ban.jails.nginx-sensitive.filter.Definition.ignoreregex;
      nginxLogs         = lib.hasInfix "access_log /var/log/nginx/access.log shincraft;" config.services.nginx.commonHttpConfig
                          && lib.hasInfix "access_log /var/log/nginx/access.json.log shincraft_json;" config.services.nginx.commonHttpConfig;
      # Journaux du proxy sans query string (jetons), y compris dans le Referer
      nginxSansQuery    = let c = config.services.nginx.commonHttpConfig; in
                          lib.hasInfix ''"$request_method $shincraft_path $server_protocol"'' c
                          && lib.hasInfix ''"uri":"$shincraft_path"'' c && lib.hasInfix ''"referer":"$shincraft_referer"'' c
                          && !lib.hasInfix ''"$request"'' c && !lib.hasInfix ''"$http_referer"'' c;
      # Referrer-Policy, nosniff et HSTS du proxy seulement si le backend n'a pas les siens ; repris
      # dans chaque vhost (un add_header du server masque ceux du bloc http)
      nginxEntetes      = let c = config.services.nginx.appendHttpConfig; in
                          lib.hasInfix "map $upstream_http_referrer_policy $shincraft_referrer_policy" c
                          && lib.hasInfix "add_header Referrer-Policy $shincraft_referrer_policy;" c
                          && lib.hasInfix "add_header X-Content-Type-Options $shincraft_nosniff;" c
                          && lib.hasInfix ''""      "max-age=31536000";'' c
                          && lib.hasInfix "add_header Referrer-Policy $shincraft_referrer_policy;" vhosts."files.mondomaine.fr".extraConfig
                          && lib.hasInfix "add_header Strict-Transport-Security $shincraft_hsts always;" vhosts."files.mondomaine.fr".extraConfig;
      # Host inconnu : 444 et poignée de main TLS refusée
      nginxHostInconnu  = let d = vhosts."_"; in d.default && d.rejectSSL && d.extraConfig == "return 444;";
      # TLS 1.2 : ECDHE + AEAD 256 bits seulement
      tls12Aead         = let c = config.services.nginx.sslCiphers; in
                          lib.isList c && c != []
                          && lib.all (s: lib.hasPrefix "ECDHE-" s && (lib.hasInfix "-GCM-" s || lib.hasInfix "CHACHA20" s) && !lib.hasInfix "AES128" s) c;
      # Certificats Let's Encrypt en ECDSA P-384
      acmeP384          = config.security.acme.certs != {}
                          && lib.all (c: c.keyType == "ec384") (lib.attrValues config.security.acme.certs);
      jobsRestic        = lib.sort lib.lessThan (lib.attrNames config.services.restic.backups) == [ "collectionnard" "kanidm" "nextcloud" "romm" ];
      # Sans startAt propre au job : heure commune de shincraft.system.backup
      jobsHeureCommune  = config.services.restic.backups.nextcloud.timerConfig.OnCalendar == "*-*-* 03:00:00";
      # Exporters selon les services ; le vhost de la page de statut nginx ne remplace pas le vhost
      # par défaut du proxy (444) hors de 127.0.0.1
      agentExporters    = config.shincraft.system.monitoring.target.exporters == { node = 9100; fail2ban = 9191; nginx = 9113; postgres = 9187; }
                          && config.services.prometheus.exporters.postgres.runAsLocalSuperUser
                          && config.systemd.services.prometheus-fail2ban-exporter.environment.F2B_WEB_LISTEN_ADDRESS == "0.0.0.0:9191"
                          && config.services.nginx.virtualHosts.localhost.locations."/".return == "444"
                          && config.services.nginx.virtualHosts."_".default;
      dumpPostgres      = lib.sort lib.lessThan config.services.postgresqlBackup.databases == [ "collectionnard" "nextcloud" ];
      secretsSops       = lib.all (n: config.sops.secrets ? ${n}) secrets;
      nextcloudApps     = lib.all (a: config.services.nextcloud.extraApps ? ${a}) [ "calendar" "user_oidc" "onlyoffice" ];
      nextcloudS3       = config.services.nextcloud.config.objectstore.s3.enable;
      nextcloudSsoOnly  = config.services.nextcloud.settings.hide_login_form
                          && lib.hasInfix "--value=0 user_oidc allow_multiple_user_backends"
                               config.systemd.services.nextcloud-oidc-provider.script;
      kanidmGroupe      = config.services.kanidm.provision.groups ? nextcloud_users
                          && config.services.kanidm.provision.systems.oauth2 ? nextcloud;
      rommConteneurs    = config.virtualisation.oci-containers.containers ? romm
                          && config.virtualisation.oci-containers.containers ? romm-db;
      # Le conteneur attend le montage de la bibliothèque (souvent un montage réseau)
      rommMontage       = lib.elem "/srv/romm" config.systemd.services.podman-romm.unitConfig.RequiresMountsFor;
      # Arrêt propre de MariaDB : podman stop laisse 90 s, systemd 120 s
      rommDbArret       = lib.elem "--stop-timeout=90" config.virtualisation.oci-containers.containers.romm-db.extraOptions
                          && config.systemd.services.podman-romm-db.serviceConfig.TimeoutStopSec > 90;
      onlyofficeJwt     = config.services.onlyoffice.jwtSecretFile == config.sops.secrets."onlyoffice/jwt-secret".path;
      onlyofficeScheme  = lib.hasInfix "X-Forwarded-Proto $onlyoffice_scheme;" config.services.nginx.virtualHosts."office.mondomaine.fr".extraConfig
                          && !lib.hasInfix "X-Forwarded-Proto $scheme;" config.services.nginx.virtualHosts."office.mondomaine.fr".extraConfig;
      onlyofficeAmqpV4  = lib.hasPrefix "amqp://guest:guest@127.0.0.1:" config.services.onlyoffice.rabbitmqUrl
                          && lib.hasPrefix "127.0.0.1:" config.services.rabbitmq.configItems."listeners.tcp.1";
      # Euro-Office : conteneur joignable par nginx seulement, documents enregistrés avant l'arrêt
      euroConteneur     = let c = config.virtualisation.oci-containers.containers.eurooffice; in
                          c.ports == [ "127.0.0.1:8086:80" ] && c.environment.ALLOW_PRIVATE_IP_ADDRESS == "true"
                          && !lib.hasSuffix ":latest" c.image
                          && c.environmentFiles == [ config.sops.templates."eurooffice.env".path ]
                          && lib.hasInfix "JWT_SECRET=${config.sops.placeholder."eurooffice/jwt-secret"}" config.sops.templates."eurooffice.env".content;
      euroArret         = let s = config.systemd.services.podman-eurooffice; in
                          builtins.match ".*prepare4shutdown.*podman stop.*" (lib.replaceStrings [ "\n" ] [ " " ] s.preStop) != null
                          && s.serviceConfig.TimeoutStopSec > 90 && lib.elem "nginx.service" s.after;
      euroScheme        = let l = vhosts."euro.mondomaine.fr".locations."/"; in
                          lib.hasInfix "X-Forwarded-Proto $eurooffice_scheme;" l.extraConfig && !l.recommendedProxySettings;
      # App Nextcloud : eurooffice remplace onlyoffice (URL et secret), les deux à la fois sont refusés
      euroNextcloud     = let
                            avec = only: (extendModules { modules = [ { shincraft.server.nextcloud = {
                              onlyoffice.enable = lib.mkForce only;
                              eurooffice = { enable = true; documentServerUrl = "https://euro.mondomaine.fr/"; };
                            }; } ]; }).config;
                            c     = avec false;
                            refus = conf: lib.any (a: !a.assertion && lib.hasInfix "choisir onlyoffice ou eurooffice" a.message) conf.assertions;
                          in c.services.nextcloud.extraApps ? eurooffice && !(c.services.nextcloud.extraApps ? onlyoffice)
                             && c.services.nextcloud.settings.eurooffice.DocumentServerUrl == "https://euro.mondomaine.fr/"
                             && builtins.fromJSON c.sops.templates."nextcloud-secrets.json".content
                                == { eurooffice.jwt_secret = c.sops.placeholder."eurooffice/jwt-secret"; }
                             && !refus c && refus (avec true);
      # Versions par défaut (une seule version majeure d'écart à chaque mise à jour)
      versionsDefaut    = lib.versions.majorMinor config.services.kanidm.package.version == "1.12"
                          && lib.versions.major config.services.nextcloud.package.version == "35";
      # Kanidm et Nextcloud sur la même machine partagent `oidc/nextcloud` : Kanidm en est
      # propriétaire, Nextcloud le copie dans son RuntimeDirectory (pas de conflit de owner)
      oidcPartage       = config.sops.secrets."oidc/nextcloud".owner == "kanidm"
                          && config.systemd.services.nextcloud-oidc-provider.serviceConfig.RuntimeDirectory == "nextcloud-oidc-provider";
      # Collectionnard : PostgreSQL en peer, secret JWT en credential systemd, service durci
      colecService      = let svc = config.systemd.services.collectionnard; in
                          lib.hasPrefix "postgres://colec_app@/collectionnard?host=/run/postgresql" svc.environment.DATABASE_URL
                          && svc.environment.MEMBER_INVITES == "true"
                          && svc.serviceConfig.LoadCredential == [ "jwt-secret:${config.sops.secrets."collectionnard/jwt-secret".path}" ]
                          && svc.serviceConfig.ProtectSystem == "strict" && svc.serviceConfig.NoNewPrivileges
                          && lib.elem "postgresql.target" svc.requires
                          && lib.elem "collectionnard-migrate.service" svc.requires && lib.elem "collectionnard-migrate.service" svc.after;
      # Migrations par le propriétaire de la base, sous un autre utilisateur système que le serveur
      colecMigrate      = let svc = config.systemd.services.collectionnard-migrate; in
                          lib.hasPrefix "postgres://collectionnard@/collectionnard?host=/run/postgresql" svc.environment.DATABASE_URL
                          && svc.serviceConfig.User == "collectionnard-migrate" && svc.serviceConfig.ProtectSystem == "strict"
                          && lib.hasInfix "collectionnard collectionnard-migrate collectionnard\n" config.services.postgresql.identMap
                          && lib.hasInfix "collectionnard collectionnard colec_app\n" config.services.postgresql.identMap;
      colecBase         = lib.elem "collectionnard" config.services.postgresql.ensureDatabases
                          && lib.any (u: u.name == "colec_app") config.services.postgresql.ensureUsers;
      colecNginx        = let vh = vhosts."colec.mondomaine.fr"; in
                          lib.hasInfix "set_real_ip_from 192.168.1.10;" vh.extraConfig
                          && lib.hasInfix "proxy_pass http://127.0.0.1:8085;" vh.locations."/api/".extraConfig
                          && lib.hasInfix "client_max_body_size 20m;" vh.locations."~ ^/api/v1/(collections/)?import$".extraConfig
                          && lib.hasInfix "Referrer-Policy no-referrer always;" vh.extraConfig
                          # Lectures publiques limitées par adresse IP (v0.9.0)
                          && lib.hasInfix "zone=colec_public_reads:10m rate=10r/s;" config.services.nginx.appendHttpConfig
                          && lib.hasInfix "limit_req zone=colec_public_reads burst=40 nodelay;"
                               vh.locations."~ ^/api/v1/(public|share|legal|notices)(/|$)".extraConfig;
    };
}
