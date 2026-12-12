# SSH durci — `shincraft.system.ssh`

Serveur OpenSSH accessible par **clé uniquement**, avec un échange de clés **post-quantique** et
des algorithmes restreints. Activé d'office par `shincraft.system.proxmoxGuest` ; sur un autre
host : `shincraft.system.ssh.enable = true`.

Les valeurs ci-dessous sont des exemples (`moi@poste`, `192.168.1.0/24`, `10.8.0.0/24`).

## Ce que fait le module

| Réglage                                  | Valeur                                         | Pourquoi                                                        |
|------------------------------------------|------------------------------------------------|-----------------------------------------------------------------|
| `PasswordAuthentication`                 | `no`                                           | Pas de mot de passe à deviner                                   |
| `KbdInteractiveAuthentication`           | `no`                                           |                                                                 |
| `AuthenticationMethods`                  | `publickey`                                    | Clé obligatoire                                                 |
| `PermitRootLogin`                        | `prohibit-password`                            | root par clé (déploiement `--target-host root@…`)               |
| `authorizedKeysInHomedir`                | `false`                                        | Seules les clés déclarées dans Nix ouvrent un accès             |
| `PubkeyAcceptedAlgorithms`               | issu de `keyTypes`                             | Types de clés utilisateur acceptés (voir plus bas)              |
| `KexAlgorithms`                          | `mlkem768x25519-sha256`, `sntrup761x25519-sha512` | Échange de clés hybride post-quantique uniquement            |
| `Ciphers`                                | ChaCha20-Poly1305, AES-GCM                     | Chiffrements authentifiés (AEAD) seulement                      |
| `Macs`                                   | HMAC-SHA2 (etm)                                |                                                                 |
| Clés host                                | ML-DSA-44 + Ed25519 (hybride) et ed25519 (plus de RSA) | La clé ed25519 est aussi la clé sops par défaut          |
| `AllowAgentForwarding`                   | `no`                                           | Un serveur compromis ne peut pas utiliser l'agent du poste      |
| `LoginGraceTime`                         | 30 s                                           |                                                                 |
| `ClientAliveInterval` × `ClientAliveCountMax` | 300 s × 2                                 | Sessions mortes fermées après 10 minutes                        |

Les redirections de port (`LocalForward` des alias SSH) restent permises.

Tous ces réglages sont en `mkDefault` : un host peut les changer (voir « Adapter un host »).

## Exigences pour les clés SSH des utilisateurs

1. **Type** : par défaut, seulement
   - `ssh-mldsa44-ed25519` (recommandé) : hybride post-quantique ML-DSA-44 + Ed25519 ;
   - `ssh-ed25519` (clé logicielle classique) ;
   - `sk-ssh-ed25519@openssh.com` et `sk-ecdsa-sha2-nistp256@openssh.com` (clé matérielle FIDO2 :
     YubiKey, SoloKey…).

   RSA, ECDSA logiciel et DSA sont refusés. RSA peut être réautorisé avec
   `keyTypes = [ "ssh-ed25519" "ssh-rsa" ]` (3072 bits minimum, vérifiés par sshd).

2. **Générée sur l'appareil**, avec une **phrase de passe** (le serveur ne peut pas le vérifier) :

   ```sh
   ssh-keygen -t mldsa44-ed25519 -a 100 -C "moi@poste"   # → ~/.ssh/id_mldsa44_ed25519
   # client qui ne connaît pas la clé hybride :
   ssh-keygen -t ed25519 -a 100 -C "moi@poste"
   # clé matérielle FIDO2, code PIN exigé à chaque utilisation :
   ssh-keygen -t ed25519-sk -O verify-required -C "moi@poste"
   ```

   `-a 100` ralentit le cassage de la phrase de passe si le fichier de clé est volé.

3. **Une clé par appareil**, avec un commentaire `utilisateur@appareil` : un appareil perdu se
   révoque en retirant sa ligne puis en déployant.

4. **Déclarée dans Nix** : `shincraft.users.<nom>.user-config.openssh.authorizedKeys` ou
   `shincraft.system.proxmoxGuest.rootSshKeys`. Un `~/.ssh/authorized_keys` posé à la main est
   ignoré.

   Des options peuvent précéder la clé, par exemple :

   ```nix
   openssh.authorizedKeys = [
     ''from="10.8.0.0/24" ssh-ed25519 AAAAC3Nza... moi@telephone''   # depuis le VPN seulement
     "verify-required sk-ssh-ed25519@openssh.com AAAAGnNr... moi@yubikey"  # PIN FIDO2 obligatoire
   ];
   ```

### Clé hybride post-quantique (`ssh-mldsa44-ed25519`)

Une clé ne sert qu'à **signer** : une session enregistrée aujourd'hui ne se déchiffre pas grâce
à elle (c'est le rôle de l'échange de clés, déjà post-quantique). Mais une clé publique est
publique : avec un ordinateur quantique, on en déduirait la clé privée Ed25519 et on pourrait
se connecter. La clé hybride oblige à casser **à la fois** ML-DSA-44 et Ed25519. ML-DSA repose
sur les réseaux euclidiens : le hybride garde Ed25519 au cas où une attaque les affaiblirait.

À savoir :
- elle ne protège que si **toutes** les clés déclarées pour le compte sont hybrides : une clé
  `ssh-ed25519` restée dans la liste reste une porte d'entrée classique ;
- elle demande un OpenSSH récent côté client et serveur (la 10.6 de nixpkgs 26.11 la gère). Les autres serveurs
  (hyperviseur, routeur, forge Git…) et les applis mobiles peuvent ne pas la connaître : garder
  une clé `ed25519` pour eux, et n'autoriser que la clé hybride sur les hosts NixOS ;
- le client essaie `~/.ssh/id_ed25519` **avant** `~/.ssh/id_mldsa44_ed25519` : préciser
  `IdentityFile ~/.ssh/id_mldsa44_ed25519` dans les alias des hosts NixOS ;
- pas de version FIDO2 : une clé matérielle reste classique ;
- ML-DSA-44 est le seul niveau proposé par OpenSSH ; la clé publique fait ~1 800 caractères.

Le serveur a aussi une **clé host** hybride (`/etc/ssh/ssh_host_mldsa44_ed25519_key`), qui
l'authentifie auprès du client. Le client l'apprend tout seul après une connexion réussie
(`UpdateHostKeys`, actif par défaut), mais il préfère encore `ssh-ed25519`. Pour l'utiliser,
ajouter `HostKeyAlgorithms ^ssh-mldsa44-ed25519` (le `^` la place en tête) dans les alias des
hosts NixOS.

### Contrôle à l'évaluation

Une clé déclarée d'un type non accepté fait échouer l'évaluation du host, avec les exigences :

```
error: Failed assertions:
- shincraft.system.ssh : clés SSH d'un type non accepté (sshd les refuserait) :
  - root : ssh-rsa moi@ancien-poste
Exigences pour les clés SSH des utilisateurs :
  - type accepté : ssh-mldsa44-ed25519, ssh-ed25519, sk-ssh-ed25519@openssh.com, sk-ecdsa-sha2-nistp256@openssh.com (shincraft.system.ssh.keyTypes) ;
  - générer : ssh-keygen -t mldsa44-ed25519 -a 100 -C "moi@poste" (hybride post-quantique)
    ou, si le client ne la connaît pas : ssh-keygen -t ed25519 -a 100 -C "moi@poste"
    ou, avec une clé FIDO2 : ssh-keygen -t ed25519-sk -O verify-required -C "moi@poste" ;
  - une clé par appareil, protégée par une phrase de passe, déclarée dans Nix
    (`~/.ssh/authorized_keys` est ignoré). Voir docs/ssh.md.
```

Un host sans aucune clé déclarée produit un avertissement : son serveur SSH serait injoignable.
Les clés de `openssh.authorizedKeys.keyFiles` ne sont pas contrôlées (fichiers lus par sshd).

## Réseaux autorisés (`allowFrom`)

Par défaut, le port SSH est ouvert à tous (`openFirewall`). Pour le réserver au réseau
d'administration et au VPN :

```nix
shincraft.system.ssh.allowFrom = [ "192.168.1.0/24" "10.8.0.0/24" ];
```

Le port sort alors de `allowedTCPPorts` et des règles `iptables` (ou `ip6tables` pour une adresse
IPv6) n'acceptent que ces sources. Pare-feu iptables uniquement.

## Adapter un host

```nix
# Client trop ancien pour l'échange post-quantique (OpenSSH < 9.0, certaines applis mobiles)
services.openssh.settings.KexAlgorithms = [
  "mlkem768x25519-sha256" "sntrup761x25519-sha512" "sntrup761x25519-sha512@openssh.com"
  "curve25519-sha256"
];
```

Pour vérifier ce qu'un client négocie : `ssh -v hôte 2>&1 | grep 'kex: algorithm'`.

## Migrer un host existant

1. **Déclarer une clé pour chaque compte qui se connecte**. Un utilisateur sans clé déclarée
   ne peut plus se connecter (seul root a ses clés via `rootSshKeys`). Les clés posées à la main dans
   `~/.ssh/authorized_keys` ne sont plus lues.
2. **Déployer en gardant une session SSH ouverte**, puis tester une **nouvelle** connexion
   avant de la fermer. Les sessions en cours survivent au redémarrage de sshd.
3. **Clé host RSA** : le serveur ne la propose plus. Les clients récents utilisent déjà la clé
   ed25519. Un client qui ne connaissait que la clé RSA demande d'accepter la clé ed25519 :
   comparer son empreinte avec celle affichée dans la console Proxmox
   (`ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub`).
