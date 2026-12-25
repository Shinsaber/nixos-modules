# Nom de machine par adresse IP, pour les sources de journaux (`remote_ip`) de la vue d'ensemble et
# des alertes : cibles, routeurs et hôte Proxmox (les cibles d'abord). Une adresse donnée par un nom
# est traduite par `networking.hosts`, avec toutes les adresses qui y portent ce nom.
{ lib, cfg, hosts }:

let
  ipsOf  = addr: let ips = lib.attrNames (lib.filterAttrs (_: names: lib.elem addr names) hosts); in
    if ips == [] then [ addr ] else ips;
  named  = addr: name: map (ip: lib.nameValuePair ip name) (ipsOf addr);
  byAddr = f: set: lib.listToAttrs (lib.concatLists (lib.mapAttrsToList f set));
in
byAddr (name: r: named r.address name) cfg.routers
  // lib.listToAttrs (lib.optionals cfg.proxmox.enable (named cfg.proxmox.address cfg.proxmox.name))
  // byAddr (host: t: named t.address host) cfg.targets
