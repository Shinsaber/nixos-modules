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
        projects = {
          site = { id = 1; hostName = "site.dev.mondomaine.fr"; packages = [ pkgs.hello ]; memoryMax = "4G"; cpuQuota = "200%"; };
          infra.id = 2;
        };
      };
    };
  };

  checks = { config, lib, extendModules, ... }:
    let
      site   = config.systemd.services.cloudcli-site;
      table  = config.environment.etc."cloudcli/firewall.nft".text;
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
      sansPrivilege        = config.users.users.site.extraGroups == [] && config.users.users.site.linger;
      dnsLocalAutorise     = lib.hasInfix "ip daddr { 192.168.1.53 } meta l4proto { tcp, udp } th dport 53 accept" table;
      reseauxBloques       = lib.hasInfix "ip daddr { 10.0.0.0/8, 192.168.0.0/16 } drop" table;
      # Paquets sans propriétaire : seuls ceux des compilations Nix sont filtrés en sortie
      sortieNixSeulement   = lib.hasInfix "jump nix-build" table && !lib.hasInfix "meta skgid !=" table;
      portsFermes          = !lib.elem 3100 config.networking.firewall.allowedTCPPorts;
      vhost                = config.services.nginx.virtualHosts."site.dev.mondomaine.fr".locations."/".proxyPass == "http://10.200.1.2:3100";
      sansVhostParDefaut   = !lib.any (lib.hasInfix "infra") (lib.attrNames config.services.nginx.virtualHosts);
      proxySeul            = lib.elem 80 config.networking.firewall.allowedTCPPorts
                          && lib.hasInfix "--dport 80 -s 192.168.1.10 -j nixos-fw-accept" config.networking.firewall.extraCommands;
      sansDhcpInterne      = lib.elem "cc-*" config.networking.dhcpcd.denyInterfaces;
      contexteAgent        = config.environment.etc ? "claude-code/CLAUDE.md";
      idEnDouble           = echoue { shincraft.server.cloudcli.projects.autre.id = 1; };
      dockerRootRefuse     = echoue { virtualisation.docker.enable = true; };
    };
}
