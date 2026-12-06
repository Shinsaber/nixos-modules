# Machine de services derrière un reverse proxy : port 80 réservé au proxy, journaux nginx sans query string,
# secrets sops post-quantiques.
{
  server = true;

  module = { lib, ... }: {
    networking.hostName = "backend";
    fileSystems."/" = { device = "/dev/disk/by-label/root"; fsType = "ext4"; };
    boot.loader.grub.device = "/dev/sda";

    # OpenSSH actif comme sur un vrai host : sops-nix ajoute alors ses clés host par défaut
    services.openssh.enable = true;

    # Clé age hybride du host, fichier dont tous les destinataires sont post-quantiques
    shincraft.system.sops = {
      ageKeyFile      = "/var/lib/sops-nix/key.txt";
      postQuantum     = true;
      defaultSopsFile = lib.mkForce (builtins.toFile "backend.yaml" ''
        sops:
            age:
                - recipient: age1pq1test
                - recipient: age1pq1autre
      '');
    };

    shincraft.server = {
      reverseProxies = [ "192.168.1.10" "fd00::10" ];
      collectionnard = {
        enable         = true;
        hostName       = "colec.mondomaine.fr";
        openFirewall   = true;
        trustedProxies = [ "192.168.1.10" ];
      };
    };
  };

  checks = { config, pkgs, lib, extendModules }:
    let
      nginx = config.services.nginx;
    in {
      sopsPostQuantique = config.sops.age.keyFile == "/var/lib/sops-nix/key.txt" && config.sops.age.sshKeyPaths == []
                          && config.sops.gnupg.sshKeyPaths == [];
      # Un seul destinataire classique (age X25519, ssh-ed25519) fait échouer l'évaluation
      sopsMixteRefuse   = let
                            c = (extendModules { modules = [ {
                              shincraft.system.sops.defaultSopsFile = lib.mkOverride 10 (builtins.toFile "mixte.yaml" ''
                                sops:
                                    age:
                                        - recipient: age1pq1test
                                        - recipient: age1qyqszqgpqyqszqgpqyqszqgp
                                        - recipient: ssh-ed25519 AAAATEST
                              '');
                            } ]; }).config;
                          in lib.any (a: !a.assertion && lib.hasInfix "mixte.yaml : age1qyqszqgpqyqs…, ssh-ed25519" a.message)
                               c.assertions;
      # Évaluées dans l'ordre : interfaces de confiance, proxies, refus (chaque -I passe en tête)
      port80Proxies     = lib.elem 80 config.networking.firewall.allowedTCPPorts
                          && lib.hasInfix (lib.concatStringsSep "\n" [
                               "ip46tables -I nixos-fw -p tcp --dport 80 -j nixos-fw-log-refuse"
                               "ip6tables -I nixos-fw -p tcp --dport 80 -s fd00::10 -j nixos-fw-accept"
                               "iptables -I nixos-fw -p tcp --dport 80 -s 192.168.1.10 -j nixos-fw-accept"
                               "ip46tables -I nixos-fw -p tcp --dport 80 -i lo -j nixos-fw-accept"
                             ]) config.networking.firewall.extraCommands;
      # Format commun sans query string, même sans le reverse proxy (pas de journal JSON)
      logsSansQuery     = lib.hasInfix ''"$request_method $shincraft_path $server_protocol"'' nginx.commonHttpConfig
                          && lib.hasInfix "access_log /var/log/nginx/access.log shincraft;" nginx.commonHttpConfig
                          && !lib.hasInfix "access.json.log" nginx.commonHttpConfig
                          && !lib.hasInfix "access_log" nginx.virtualHosts."colec.mondomaine.fr".extraConfig;
    };
}
