{ config, lib, ... }:

with lib;
let
  cfg = config.shincraft.system.ssh;

  # Algorithmes de signature acceptés par sshd pour un type de clé (une clé `ssh-rsa` signe en SHA-2)
  algorithms = type: if type == "ssh-rsa" then [ "rsa-sha2-512" "rsa-sha2-256" ] else [ type ];

  # Type d'une ligne authorized_keys : le mot qui précède la clé en base64 (« AAAA… »),
  # après d'éventuelles options (`from="…"`, `verify-required`…)
  words   = line: filter (w: w != "") (splitString " " line);
  keyType = line:
    let
      w   = words line;
      idx = findFirst (i: hasPrefix "AAAA" (elemAt w (i + 1))) null (range 0 (length w - 2));
    in if idx == null then "(format inconnu)" else elemAt w idx;
  comment = line: let w = words line; in
    if w != [] && !hasPrefix "AAAA" (last w) then last w else "";

  refusedKeys = concatLists (mapAttrsToList (user: u:
    map (key: "  - ${user} : ${keyType key} ${comment key}")
      (filter (key: !(elem (keyType key) cfg.keyTypes)) u.openssh.authorizedKeys.keys)
  ) config.users.users);

  hasKeys = any (u: u.openssh.authorizedKeys.keys != [] || u.openssh.authorizedKeys.keyFiles != [])
    (attrValues config.users.users);

  requirements = ''
    Exigences pour les clés SSH des utilisateurs :
      - type accepté : ${concatStringsSep ", " cfg.keyTypes} (shincraft.system.ssh.keyTypes) ;
      - générer : ssh-keygen -t mldsa44-ed25519 -a 100 -C "moi@poste" (hybride post-quantique)
        ou, si le client ne la connaît pas : ssh-keygen -t ed25519 -a 100 -C "moi@poste"
        ou, avec une clé FIDO2 : ssh-keygen -t ed25519-sk -O verify-required -C "moi@poste" ;
      - une clé par appareil, protégée par une phrase de passe, déclarée dans Nix
        (`~/.ssh/authorized_keys` est ignoré). Voir docs/ssh.md.'';
in
{
  config = mkIf cfg.enable (mkMerge [
    {
      services.openssh = {
        enable                  = true;
        openFirewall            = mkDefault (cfg.allowFrom == []);
        # Seules les clés déclarées dans Nix (users.users.<nom>.openssh.authorizedKeys) ouvrent
        # un accès : une clé ajoutée à la main dans ~/.ssh/authorized_keys n'est pas lue
        authorizedKeysInHomedir = mkDefault false;
        # Clés host hybride post-quantique (ML-DSA-44 + Ed25519) et ed25519 (c'est aussi la clé sops
        # par défaut, et celle des clients qui ne connaissent pas l'hybride) : plus de clé RSA
        hostKeys                = mkDefault [
          { type = "mldsa44-ed25519"; path = "/etc/ssh/ssh_host_mldsa44_ed25519_key"; }
          { type = "ed25519";         path = "/etc/ssh/ssh_host_ed25519_key"; }
        ];
        settings = {
          PasswordAuthentication       = mkDefault false;
          KbdInteractiveAuthentication = mkDefault false;
          AuthenticationMethods        = mkDefault "publickey";
          PermitRootLogin              = mkDefault "prohibit-password";
          PubkeyAcceptedAlgorithms     = mkDefault (concatStringsSep "," (concatMap algorithms cfg.keyTypes));
          # Échange de clés hybride post-quantique uniquement (ML-KEM ou NTRU Prime, + X25519).
          # Client trop ancien (OpenSSH < 9.0, certaines applis mobiles) : ajouter "curve25519-sha256" dans le host.
          KexAlgorithms                = mkDefault [ "mlkem768x25519-sha256" "sntrup761x25519-sha512" "sntrup761x25519-sha512@openssh.com" ];
          Ciphers                      = mkDefault [ "chacha20-poly1305@openssh.com" "aes256-gcm@openssh.com" "aes128-gcm@openssh.com" ];
          Macs                         = mkDefault [ "hmac-sha2-512-etm@openssh.com" "hmac-sha2-256-etm@openssh.com" ];
          # Un serveur compromis ne peut pas réutiliser l'agent SSH du poste. Les redirections de
          # port (LocalForward) restent permises.
          AllowAgentForwarding         = mkDefault false;
          LoginGraceTime               = mkDefault 30;
          # Sessions mortes (réseau coupé) fermées après 10 minutes
          ClientAliveInterval          = mkDefault 300;
          ClientAliveCountMax          = mkDefault 2;
        } // optionalAttrs (elem "ssh-rsa" cfg.keyTypes) {
          RequiredRSASize              = mkDefault 3072;
        };
      };

      assertions = [{
        assertion = refusedKeys == [];
        message   = ''
          shincraft.system.ssh : clés SSH d'un type non accepté (sshd les refuserait) :
          ${concatStringsSep "\n" refusedKeys}
          ${requirements}'';
      }];

      warnings = optional (!hasKeys) ''
        shincraft.system.ssh : aucun utilisateur n'a de clé SSH déclarée, la connexion par mot de passe
        est coupée : le serveur SSH est injoignable.
        ${requirements}'';
    }

    # SSH réservé à certains réseaux : règles ajoutées à nixos-fw avant le refus final (le port
    # n'est plus dans allowedTCPPorts)
    (mkIf (cfg.allowFrom != []) {
      networking.firewall.extraCommands = concatMapStrings (net: concatMapStrings (port:
        "${if hasInfix ":" net then "ip6tables" else "iptables"} -A nixos-fw -p tcp --dport ${toString port} -s ${net} -j nixos-fw-accept\n"
      ) config.services.openssh.ports) cfg.allowFrom;

      assertions = [{
        assertion = !config.networking.nftables.enable;
        message   = "shincraft.system.ssh.allowFrom : seul le pare-feu iptables est géré (networking.nftables.enable = false).";
      }];
    })
  ]);
}
