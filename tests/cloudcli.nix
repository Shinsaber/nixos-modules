# Machine de développement : une instance CloudCLI isolée par projet. L'isolation elle-même est vérifiée sur
# de vraies VM par tests/vm/cloudcli.nix (hors `nix flake check`).
{
  server = true;

  module = { pkgs, ... }: {
    networking.hostName = "dev";
    shincraft = {
      system.proxmoxGuest = { enable = true; firmware = "uefi"; disko = true; rootSshKeys = [ "ssh-ed25519 AAAATEST moi@poste" ]; };
      # Modules limités au pare-feu iptables : CloudCLI doit fonctionner avec eux
      system.ssh.allowFrom  = [ "192.168.1.0/24" ];
      system.monitoring     = { enable = true; server = "192.168.1.20"; address = "192.168.1.30"; };
      server.reverseProxies = [ "192.168.1.10" ];
      server.cloudcli = {
        enable          = true;
        port            = 3100;
        openFirewall    = true;
        networkPrefix   = "10.200";
        dns             = [ "192.168.1.53" ];
        blockedNetworks = [ "10.0.0.0/8" "192.168.0.0/16" ];
        allowedEndpoints = [ { address = "192.168.1.10"; port = 443; } { address = "192.168.1.11"; port = 8443; } ];
        plugins         = [ "terminal" "project-stats" ];
        voice           = { enable = true; model = "/var/lib/modele.bin"; language = "auto"; threads = 2; port = 8200; idleTimeout = "5min"; memoryMax = "3G"; timeout = 120; };
        projects = {
          site = { id = 1; hostName = "site.dev.mondomaine.fr"; appName = "Mon site"; packages = [ pkgs.hello ]; memoryMax = "4G"; cpuQuota = "200%";
                   plugins = [ "claude-usage" "scheduled-prompts" "claude-usage" ];
                   previews = { "site-app.dev.mondomaine.fr" = 8000; "site-doc.dev.mondomaine.fr" = 8001; }; };
          infra.id = 2;
        };
      };
    };
  };

  checks = { config, lib, extendModules, ... }:
    let
      site   = config.systemd.services.cloudcli-site;
      infra  = config.systemd.services.cloudcli-infra;
      relais  = config.systemd.services.voice-cloudcli-site;
      whisper = config.systemd.services.voice-cloudcli.serviceConfig;
      sansVoix = (extendModules { modules = [ ({ lib, ... }: { shincraft.server.cloudcli.voice.enable = lib.mkForce false; }) ]; }).config;
      table  = config.environment.etc."cloudcli/firewall.nft".text;
      montes = s: lib.filter (lib.hasInfix "/.claude-code-ui/plugins/") s.serviceConfig.BindReadOnlyPaths;
      echoue = module: lib.any (a: !a.assertion) (extendModules { modules = [ module ]; }).config.assertions;
    in
    {
      uneInstanceParProjet = config.systemd.services ? cloudcli-infra;
      port                 = site.environment.SERVER_PORT == "3100";
      espaceReseau         = site.serviceConfig.NetworkNamespacePath == "/run/netns/cc-site"
                          && config.systemd.services."user@2001".serviceConfig.NetworkNamespacePath == "/run/netns/cc-site";
      adresse              = lib.hasInfix "10.200.1.2/30" config.systemd.services.cloudcli-netns-site.script;
      outils               = lib.any (p: lib.getName p == "hello") site.path;
      limites              = config.systemd.slices.user-2001.sliceConfig.MemoryMax == "4G"
                          && config.systemd.slices.user-2001.sliceConfig.CPUQuota == "200%";
      dockerRootless       = config.virtualisation.docker.rootless.enable && !config.virtualisation.docker.enable;
      dockerDansLeTerminal = lib.hasInfix ''/srv/cloudcli/site/home) export DOCKER_HOST="unix:///run/user/2001/docker.sock" ;;'' config.environment.extraInit
                          && lib.hasInfix ''/srv/cloudcli/infra/home) export DOCKER_HOST="unix:///run/user/2002/docker.sock" ;;'' config.environment.extraInit;
      sansPrivilege        = config.users.users.site.extraGroups == [] && config.users.users.site.linger;
      dnsLocalAutorise     = lib.hasInfix "ip daddr { 192.168.1.53 } meta l4proto { tcp, udp } th dport 53 accept" table;
      reseauxBloques       = lib.hasInfix "ip daddr { 10.0.0.0/8, 192.168.0.0/16 } drop" table;
      # Exceptions acceptées avant le blocage, pour les projets seulement (pas les compilations Nix)
      servicesAutorises    = lib.all (r: lib.hasInfix r (lib.head (lib.splitString "iifname \"cc-*\" ip daddr { 10.0.0.0/8" table)))
                               [ "iifname \"cc-*\" ip daddr 192.168.1.10 tcp dport 443 accept" "iifname \"cc-*\" ip daddr 192.168.1.11 tcp dport 8443 accept" ]
                          && !lib.hasInfix "192.168.1.10" (lib.last (lib.splitString "chain nix-build" table));
      # Paquets sans propriétaire : seuls ceux des compilations Nix sont filtrés en sortie
      sortieNixSeulement   = lib.hasInfix "jump nix-build" table && !lib.hasInfix "meta skgid !=" table;
      portsFermes          = !lib.elem 3100 config.networking.firewall.allowedTCPPorts;
      vhost                = config.services.nginx.virtualHosts."site.dev.mondomaine.fr".locations."/".proxyPass == "http://10.200.1.2:3100";
      manifesteRenomme     = lib.hasSuffix "-cloudcli-manifest-site.json"
                               config.services.nginx.virtualHosts."site.dev.mondomaine.fr".locations."= /manifest.json".alias
                          && config.shincraft.server.cloudcli.projects.infra.appName == "infra";
      apercus              = lib.mapAttrs (_: v: v.locations."/".proxyPass) (lib.filterAttrs (n: _: lib.hasPrefix "site-" n) config.services.nginx.virtualHosts)
                             == { "site-app.dev.mondomaine.fr" = "http://10.200.1.2:8000"; "site-doc.dev.mondomaine.fr" = "http://10.200.1.2:8001"; };
      apercusConnus        = site.environment.CLOUDCLI_PREVIEWS == "https://site-app.dev.mondomaine.fr=8000 https://site-doc.dev.mondomaine.fr=8001"
                          && !(infra.environment ? CLOUDCLI_PREVIEWS);
      apercuEnDouble       = echoue { shincraft.server.cloudcli.projects.infra.previews."site-app.dev.mondomaine.fr" = 8000; }
                          && !echoue {};
      sansVhostParDefaut   = !lib.any (lib.hasInfix "infra") (lib.attrNames config.services.nginx.virtualHosts);
      proxySeul            = lib.elem 80 config.networking.firewall.allowedTCPPorts
                          && lib.hasInfix "--dport 80 -s 192.168.1.10 -j nixos-fw-accept" config.networking.firewall.extraCommands;
      sansDhcpInterne      = lib.elem "cc-*" config.networking.dhcpcd.denyInterfaces;
      contexteAgent        = config.environment.etc ? "claude-code/CLAUDE.md";
      claudeUnstable       = config.shincraft.server.cloudcli.claudeCodePackage.version == (extendModules {})._module.args.unstable.claude-code.version;
      # Liste commune, remplacée par celle du projet ; montage en lecture seule dans le dossier de CloudCLI
      pluginsCommuns       = lib.length (montes infra) == 2
                          && lib.any (lib.hasSuffix ":/srv/cloudcli/infra/home/.claude-code-ui/plugins/cloudcli-plugin-terminal") (montes infra);
      pluginsDuProjet      = lib.length (montes site) == 2 && lib.hasInfix "cloudcli-plugin-claude-usage" (lib.head (montes site));
      resolvConfGarde      = lib.any (lib.hasSuffix ":/etc/resolv.conf") site.serviceConfig.BindReadOnlyPaths;
      pointsDeMontage      = lib.elem "d /srv/cloudcli/site/home/.claude-code-ui/plugins/cloudcli-plugin-claude-usage 0700 site site -"
                               config.systemd.tmpfiles.rules;
      idEnDouble           = echoue { shincraft.server.cloudcli.projects.autre.id = 1; };
      dockerRootRefuse     = echoue { virtualisation.docker.enable = true; };
      # Dictée : écoute dans l'espace réseau du projet, relais et whisper dans un autre, sans réseau
      voixDuProjet         = site.environment.VOICE_API_BASE_URL == "http://127.0.0.1:8200/v1"
                          && site.environment.VOICE_TIMEOUT_MS == "120000";
      voixEcoute           = config.systemd.sockets.voice-cloudcli-site.listenStreams == [ "127.0.0.1:8200" ]
                          && config.systemd.sockets.voice-cloudcli-site.socketConfig.NetworkNamespacePath == "/run/netns/cc-site"
                          && config.systemd.sockets ? voice-cloudcli-infra;
      voixRelais           = relais.unitConfig.JoinsNamespaceOf == "voice-cloudcli.service" && relais.serviceConfig.PrivateNetwork
                          && lib.hasInfix "--exit-idle-time=5min 127.0.0.1:8200" relais.serviceConfig.ExecStart;
      voixServeur          = whisper.PrivateNetwork && whisper.MemoryMax == "3G"
                          && lib.all (x: lib.hasInfix x whisper.ExecStart)
                               [ "/v1/audio/transcriptions" "--model /var/lib/modele.bin" "--language auto" "--threads 2" "--port 8200" "--convert" ];
      voixALaDemande       = config.systemd.services.voice-cloudcli.wantedBy == [] && config.systemd.services.voice-cloudcli.unitConfig.StopWhenUnneeded;
      voixDelaiNginx       = lib.hasInfix "proxy_read_timeout 120s;" config.services.nginx.virtualHosts."site.dev.mondomaine.fr".locations."/".extraConfig;
      voixFacultative      = !(sansVoix.systemd.services ? voice-cloudcli) && sansVoix.systemd.sockets.voice-cloudcli-site or null == null
                          && !(sansVoix.systemd.services.cloudcli-site.environment ? VOICE_API_BASE_URL);
    };
}
